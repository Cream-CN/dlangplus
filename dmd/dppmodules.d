/**
 * D++ module/library dependency checks.
 *
 * Currently implements static rejection of cyclic `import` graphs. Runtime
 * and standard library modules are exempt, mirroring the D++ GC policy
 * transition exemptions, so Phobos/druntime can still be bootstrapped.
 */

module dmd.dppmodules;


import dmd.dmodule;
import dmd.errors;
import dmd.globals;
import dmd.location;

import core.stdc.stdio : FILE, fclose, ferror, fopen, fprintf, fputc, fputs;
import core.stdc.string : strlen;

/// One structured D++ annotation record emitted by `--dpp-metadata`.
private struct DppMetadataAnnotation
{
    string moduleName;
    string fileName;
    uint line;
    uint column;
    string kind;   // "trusted" or "template"
    string name;   // template name (empty for @trusted sites)
    string reason;
    string doc;
}

private __gshared DppMetadataAnnotation[] dppMetadataAnnotations;

private string dppDupCString(const(char)* p)
{
    if (!p)
        return null;
    return p[0 .. strlen(p)].idup;
}

/// Record a `@trusted("reason")` annotation for `--dpp-metadata`.
extern (D) void dppRecordTrusted(string moduleName, string fileName, Loc loc, string reason)
{
    if (!global.params.dppMetadataPath)
        return;
    dppMetadataAnnotations ~= DppMetadataAnnotation(
        moduleName, fileName, loc.linnum(), loc.charnum(),
        "trusted", null, reason, null);
}

/// Record a template `@reason("...")` / `@doc("...")` annotation.
extern (D) void dppRecordTemplate(string moduleName, string fileName, Loc loc,
    const(char)* name, const(char)* reason, const(char)* doc)
{
    if (!global.params.dppMetadataPath || (!reason && !doc))
        return;
    dppMetadataAnnotations ~= DppMetadataAnnotation(
        moduleName, fileName, loc.linnum(), loc.charnum(),
        "template", dppDupCString(name), dppDupCString(reason), dppDupCString(doc));
}

private void dppWriteJsonString(FILE* f, string s)
{
    fputc('"', f);
    const(ubyte)[] bytes = cast(const(ubyte)[]) s;
    size_t i = 0;
    while (i < bytes.length)
    {
        const ubyte c = bytes[i];
        if (c < 0x80)
        {
            switch (c)
            {
            case '"': fputs("\\\"", f); break;
            case '\\': fputs("\\\\", f); break;
            case '\n': fputs("\\n", f); break;
            case '\r': fputs("\\r", f); break;
            case '\t': fputs("\\t", f); break;
            case '\b': fputs("\\b", f); break;
            case '\f': fputs("\\f", f); break;
            default:
                if (c < 0x20)
                    fprintf(f, "\\u%04x", cast(uint) c);
                else
                    fputc(c, f);
                break;
            }
            i++;
            continue;
        }

        // Preserve valid UTF-8 sequences; escape stray bytes so that the
        // emitted metadata is always syntactically valid UTF-8 JSON.
        size_t seqLen;
        uint cp;
        if (c >= 0xC2 && c <= 0xDF)
        {
            seqLen = 2;
            cp = c & 0x1F;
        }
        else if (c >= 0xE0 && c <= 0xEF)
        {
            seqLen = 3;
            cp = c & 0x0F;
        }
        else if (c >= 0xF0 && c <= 0xF4)
        {
            seqLen = 4;
            cp = c & 0x07;
        }
        else
        {
            seqLen = 0;
            cp = 0;
        }

        bool valid = seqLen != 0 && i + seqLen <= bytes.length;
        if (valid)
        {
            foreach (j; 1 .. seqLen)
            {
                const ubyte b = bytes[i + j];
                if ((b & 0xC0) != 0x80)
                {
                    valid = false;
                    break;
                }
                cp = (cp << 6) | (b & 0x3F);
            }
        }
        if (valid)
        {
            if ((seqLen == 2 && cp < 0x80) ||
                (seqLen == 3 && cp < 0x800) ||
                (seqLen == 4 && cp < 0x10000) ||
                cp > 0x10FFFF ||
                (cp >= 0xD800 && cp <= 0xDFFF))
                valid = false;
        }

        if (valid)
        {
            foreach (j; 0 .. seqLen)
                fputc(bytes[i + j], f);
            i += seqLen;
        }
        else
        {
            fprintf(f, "\\u%04x", cast(uint) c);
            i++;
        }
    }
    fputc('"', f);
}

/// Write all collected annotations as a JSON document to `path`.
/// Returns: true on success.
extern (D) bool dppWriteMetadata(const(char)* path)
{
    if (!path)
        return true;
    FILE* f = fopen(path, "wb");
    if (!f)
    {
        error(Loc.initial, "D++ metadata: could not open `%s` for writing", path);
        return false;
    }
    fputs("{\n  \"format\": \"dpp-metadata-v1\",\n  \"annotations\": [", f);
    foreach (i, a; dppMetadataAnnotations)
    {
        fputs(i == 0 ? "\n" : ",\n", f);
        fputs("    {\"module\": ", f);
        dppWriteJsonString(f, a.moduleName);
        fputs(", \"file\": ", f);
        dppWriteJsonString(f, a.fileName);
        fprintf(f, ", \"line\": %u, \"column\": %u, \"kind\": ", a.line, a.column);
        dppWriteJsonString(f, a.kind);
        if (a.name)
        {
            fputs(", \"name\": ", f);
            dppWriteJsonString(f, a.name);
        }
        if (a.reason)
        {
            fputs(", \"reason\": ", f);
            dppWriteJsonString(f, a.reason);
        }
        if (a.doc)
        {
            fputs(", \"doc\": ", f);
            dppWriteJsonString(f, a.doc);
        }
        fputc('}', f);
    }
    fputs("\n  ]\n}\n", f);
    int failed = ferror(f);
    failed |= fclose(f);
    if (failed)
    {
        error(Loc.initial, "D++ metadata: failed to write `%s`", path);
        return false;
    }
    return true;
}

private bool dppIsRuntimeModule(Module m)
{
    return dppIsRuntimeOrStdModule(m);
}

/**
 * Reject cyclic module import graphs with the cycle path in the diagnostic.
 * Called once after the first semantic pass, when all reachable `aimports`
 * lists are populated.
 */
extern (D) void dppCheckImportCycles()
{
    if (global.params.dppLegacyD)
        return;

    ubyte[Module] state; // 0 = unvisited, 1 = on stack, 2 = finished
    Module[] stack;

    void dfs(Module m)
    {
        state[m] = 1;
        stack ~= m;

        foreach (dep; m.aimports)
        {
            if (!dep)
                continue;
            if (dppIsRuntimeModule(dep))
                continue;

            const st = state.get(dep, 0);
            if (st == 0)
            {
                dfs(dep);
            }
            else if (st == 1)
            {
                size_t start = 0;
                while (start < stack.length && stack[start] !is dep)
                    start++;

                if (start < stack.length)
                {
                    char[] path;
                    foreach (i; start .. stack.length)
                    {
                        if (i > start)
                            path ~= " -> ";
                        auto name = stack[i].toChars();
                        path ~= name[0 .. strlen(name)];
                    }
                    path ~= " -> ";
                    auto depName = dep.toChars();
                    path ~= depName[0 .. strlen(depName)];

                    error(stack[start].loc, "D++ cyclic import detected: %.*s",
                        cast(int)path.length, path.ptr);
                }
            }
        }

        stack.length = stack.length - 1;
        state[m] = 2;
    }

    foreach (m; Module.amodules)
    {
        if (m && !dppIsRuntimeModule(m) && state.get(m, 0) == 0)
            dfs(m);
    }
}
