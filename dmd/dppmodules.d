/**
 * D++ module/library dependency checks.
 *
 * Currently implements static rejection of cyclic `import` graphs. Runtime
 * and standard library modules are exempt, mirroring the D++ GC policy
 * transition exemptions, so Phobos/druntime can still be bootstrapped.
 */

module dmd.dppmodules;


import dmd.dmodule;
import dmd.dsymbol;
import dmd.errors;
import dmd.expression;
import dmd.globals;
import dmd.identifier;
import dmd.location;

import core.stdc.stdio : FILE, fclose, ferror, fopen, fprintf, fputc, fputs, snprintf;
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

/// Versioned prefix used for compiler-internal builtin attribute markers.
/// Fields are length-prefixed so arbitrary argument bytes and empty strings
/// are represented unambiguously; user source strings using this reserved
/// prefix are treated as internal compiler attributes.
enum string dppBuiltinAttrPrefix = "__dlangplus_attr_v2__:";

/// Convert a D++ builtin attribute spelling to its canonical internal name.
extern (D) bool dppBuiltinAttrName(const(char)[] raw, out string canonical)
{
    switch (raw)
    {
        case "_Dlangplus_Inline_":       canonical = "inline"; return true;
        case "_Dlangplus_Pure_":         canonical = "pure"; return true;
        case "_Dlangplus_Const_":        canonical = "constfn"; return true;
        case "_Dlangplus_unInline_":     canonical = "noinline"; return true;
        case "_Global_":                 canonical = "global"; return true;
        case "_Dlangplus_unnull_":       canonical = "nonnull"; return true;
        case "_Dlangplus_noDiscard_":    canonical = "nodiscard"; return true;
        case "nodiscard":                canonical = "nodiscard"; return true;
        case "_Dlangplus_Used_":         canonical = "used"; return true;
        case "_Dlangplus_PackedStruct_": canonical = "packed"; return true;
        case "_Dlangplus_noAlias_":      canonical = "noalias_return"; return true;
        case "_Dlangplus_RestrictPoint_": canonical = "restrict"; return true;
        case "__llvmattribute__":        canonical = "llvmattr"; return true;
        default: return false;
    }
}

private string dppDecimal(size_t n)
{
    char[32] buf;
    const len = snprintf(buf.ptr, buf.length, "%llu",
        cast(ulong) n);
    return buf[0 .. len].idup;
}

private string dppMarkerField(string value)
{
    if (!value)
        return "0:";
    return dppDecimal(value.length) ~ ":" ~ value;
}

/// Build the length-prefixed, runtime-nonce string payload for a builtin
/// attribute marker. Fields: original spelling, canonical name, arg1, arg2.
extern (D) string dppMakeBuiltinAttrMarker(string rawName, string kind,
    string arg1 = null, string arg2 = null)
{
    return dppBuiltinAttrPrefix ~ dppMarkerField(rawName) ~
        dppMarkerField(kind) ~ dppMarkerField(arg1) ~ dppMarkerField(arg2);
}

/// Decode a marker string into its spelling, canonical name and up to two
/// arguments. Length prefixes make arbitrary bytes in arguments unambiguous.
extern (D) bool dppDecodeBuiltinAttrMarker(const(char)[] s,
    out string rawName, out string kind, out string arg1, out string arg2)
{
    rawName = null;
    kind = null;
    arg1 = null;
    arg2 = null;
    if (s.length < dppBuiltinAttrPrefix.length ||
        s[0 .. dppBuiltinAttrPrefix.length] != dppBuiltinAttrPrefix)
        return false;

    size_t pos = dppBuiltinAttrPrefix.length;
    string[4] fields;
    foreach (idx; 0 .. 4)
    {
        if (pos >= s.length)
            return false;
        size_t n = 0;
        size_t digits = 0;
        while (pos < s.length && s[pos] >= '0' && s[pos] <= '9')
        {
            if (digits >= 18)
                return false;
            n = n * 10 + cast(size_t)(s[pos] - '0');
            digits++;
            pos++;
        }
        if (digits == 0 || pos >= s.length || s[pos] != ':')
            return false;
        pos++;
        if (n > s.length - pos)
            return false;
        fields[idx] = s[pos .. pos + n].idup;
        pos += n;
    }
    if (pos != s.length)
        return false;
    rawName = fields[0];
    kind = fields[1];
    arg1 = fields[2];
    arg2 = fields[3];
    return true;
}

/// Reserved identifier prefix used by parser-lowered `_Global_` references.
/// It contains `:`, so user source identifiers cannot collide with it.
enum string dppGlobalAliasIdentPrefix = "__dpp_global_alias__:";

/// Decode a parser-lowered `_Global_` identifier back to its source spelling.
extern (D) bool dppDecodeGlobalAliasIdent(Identifier ident, out string original)
{
    original = null;
    if (!ident)
        return false;
    auto text = ident.toString();
    if (text.length <= dppGlobalAliasIdentPrefix.length ||
        text[0 .. dppGlobalAliasIdentPrefix.length] != dppGlobalAliasIdentPrefix)
        return false;
    original = text[dppGlobalAliasIdentPrefix.length .. $].idup;
    return true;
}

/// Check whether an expression tree contains a marker for the given attribute.
extern (D) bool dppExpressionHasBuiltinAttr(Expression e, string kind)
{
    if (!e)
        return false;
    if (auto se = e.isStringExp())
    {
        if (se.sz != 1)
            return false;
        string raw, k, a1, a2;
        return dppDecodeBuiltinAttrMarker(se.peekString(), raw, k, a1, a2) && k == kind;
    }
    if (auto te = e.isTupleExp())
    {
        if (te.exps)
            foreach (x; *te.exps)
                if (dppExpressionHasBuiltinAttr(x, kind))
                    return true;
    }
    return false;
}

/// Check whether a symbol's user-defined attributes include a D++ builtin marker.
extern (D) bool dppHasBuiltinAttr(Dsymbol sym, string kind)
{
    if (!sym || !sym.userAttribDecl || !sym.userAttribDecl.atts)
        return false;
    foreach (e; *sym.userAttribDecl.atts)
        if (dppExpressionHasBuiltinAttr(e, kind))
            return true;
    return false;
}

/// Retrieve the original attribute spelling for a builtin marker, if present.
extern (D) bool dppGetBuiltinAttrRawName(Dsymbol sym, string kind, out string rawName)
{
    rawName = null;
    if (!sym || !sym.userAttribDecl || !sym.userAttribDecl.atts)
        return false;
    foreach (e; *sym.userAttribDecl.atts)
    {
        if (auto se = e.isStringExp())
        {
            if (se.sz != 1)
                continue;
            string raw, k, a1, a2;
            if (dppDecodeBuiltinAttrMarker(se.peekString(), raw, k, a1, a2) && k == kind)
            {
                rawName = raw;
                return true;
            }
        }
    }
    return false;
}

/// Retrieve the first string argument attached to a builtin marker, if any.
extern (D) bool dppGetBuiltinAttrArg(Dsymbol sym, string kind, out string arg1)
{
    arg1 = null;
    if (!sym || !sym.userAttribDecl || !sym.userAttribDecl.atts)
        return false;
    foreach (e; *sym.userAttribDecl.atts)
    {
        if (auto se = e.isStringExp())
        {
            if (se.sz != 1)
                continue;
            string raw, k, a1, a2;
            if (dppDecodeBuiltinAttrMarker(se.peekString(), raw, k, a1, a2) && k == kind)
            {
                arg1 = a1;
                return true;
            }
        }
    }
    return false;
}
