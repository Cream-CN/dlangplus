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

    if (s.isUnitTestDeclaration())
    {
        error(s.loc, "`unittest` is not allowed in a .dppi interface file");
        return;
    }
    if (s.isStaticCtorDeclaration() || s.isStaticDtorDeclaration() ||
        s.isSharedStaticCtorDeclaration() || s.isSharedStaticDtorDeclaration())
    {
        error(s.loc, "static constructors/destructors are not allowed in a .dppi interface file");
        return;
    }
    if (auto f = s.isFuncDeclaration())
    {
        if (f.fbody)
            error(f.loc, "function body is not allowed in a .dppi interface file; declare `%s` without a body", f.toPrettyChars());
        return;
    }
    if (s.isTemplateDeclaration())
        return; // template definitions are part of the declaration interface
    if (auto ad = s.isAttribDeclaration())
    {
        validateList(ad.decl);
        if (ad.dsym == DSYM.conditionalDeclaration || ad.dsym == DSYM.staticIfDeclaration)
        {
            auto cd = cast(ConditionalDeclaration) ad;
            validateList(cd.elsedecl);
        }
        return;
    }
    if (auto agg = s.isAggregateDeclaration())
    {
        validateList(agg.members);
        return;
    }
}

extern (D) void dppValidateInterface(Module m)
{
    if (!m || !m.dppInterfaceFile)
        return;
    validateList(m.members);
}
