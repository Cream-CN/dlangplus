/**
 * D++ numeric narrowing conversion checking.
 *
 * D++ rejects implicit numeric conversions that lose range or precision;
 * callers must use an explicit `cast` or `to!`. `-Wnarrowing` downgrades the
 * diagnostic to a warning and `-legacy-d` disables the check.
 */

module dmd.dppnarrowing;

import core.stdc.string : strcmp, strncmp;

import dmd.astcodegen;
import dmd.astenums;
import dmd.dcast : intRangeFromType;
import dmd.declaration;
import dmd.dmodule;
import dmd.errors;
import dmd.expression;
import dmd.func;
import dmd.globals;
import dmd.location;
import dmd.mtype;
import dmd.statement;
import dmd.typesem;
import dmd.visitor;

private extern (D) bool dppNarrowingExemptModule(FuncDeclaration f)
{
    if (!f)
        return false;
    Module m = f.getModule();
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
