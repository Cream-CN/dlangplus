/**
 * D++ module/library dependency checks.
 *
 * Currently implements static rejection of cyclic `import` graphs. Runtime
 * and standard library modules are exempt, mirroring the D++ GC policy
 * transition exemptions, so Phobos/druntime can still be bootstrapped.
 */

module dmd.dppmodules;

import core.stdc.string : strcmp, strncmp, strlen;

import dmd.dmodule;
import dmd.errors;
import dmd.globals;
import dmd.location;

private bool dppIsRuntimeModule(Module m)
{
    if (!m)
        return false;

    const(char)* name = m.toChars();
    static immutable string[] prefixes = ["std.", "core.", "rt.", "ldc.", "etc."];
    foreach (prefix; prefixes)
    {
        if (strncmp(name, prefix.ptr, prefix.length) == 0)
            return true;
    }
    return strcmp(name, "object") == 0;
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
