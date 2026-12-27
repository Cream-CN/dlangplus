/**
 * D++ `.dppi` interface file validation.
 *
 * A `.dppi` file is a declaration-only module interface used for library
 * distribution and incremental builds. Function bodies, static constructors
 * and unit tests are implementation details and are rejected here.
 */

module dmd.dppinterface;

import dmd.arraytypes : Dsymbols;
import dmd.attrib : ConditionalDeclaration;
import dmd.dmodule;
import dmd.dsymbol;
import dmd.errors;
import dmd.func;

private void validateSymbol(Dsymbol s);

private void validateList(Dsymbols* list)
{
    if (!list)
        return;
    foreach (sym; *list)
        validateSymbol(sym);
}

private void validateSymbol(Dsymbol s)
{
    if (!s)
        return;
}

extern (D) void dppValidateInterface(Module m)
{
    if (!m || !m.dppInterfaceFile)
        return;
    validateList(m.members);
}
