/**
 * D++ numeric narrowing conversion checking.
 *
 * D++ rejects implicit numeric conversions that lose range or precision;
 * callers must use an explicit `cast` or `to!`. `-Wnarrowing` downgrades the
 * diagnostic to a warning and `-legacy-d` disables the check.
 */

module dmd.dppnarrowing;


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
    return dppIsRuntimeOrStdModule(f.getModule());
}

/**
 * Returns true when converting `from` to `to` can lose integer range,
 * floating-point precision, or a fractional part.
 */
private extern (D) bool isNarrowing(Type fromRaw, Type toRaw)
{
    if (!fromRaw || !toRaw)
        return false;
    auto from = fromRaw.toBasetype();
    auto to = toRaw.toBasetype();
    if (!from.isTypeBasic() || !to.isTypeBasic())
        return false;

    const fromInt = from.isIntegral();
    const toInt = to.isIntegral();
    const fromFloat = from.isFloating();
    const toFloat = to.isFloating();
    if (!(fromInt || fromFloat) || !(toInt || toFloat))
        return false;

    if (fromInt && toInt)
    {
        auto src = intRangeFromType(from);
        auto dst = intRangeFromType(to);
        return !dst.contains(src);
    }
    if (fromFloat && toFloat)
        return from.size() > to.size();
    if (fromInt && toFloat)
    {
        size_t mantissa;
        switch (to.ty)
        {
            case Tfloat32: mantissa = 24; break;
            case Tfloat64: mantissa = 53; break;
            default: mantissa = 64; break;
        }
        if (to.size() <= 4)
            mantissa = 24;
        else if (to.size() == 8)
            mantissa = 53;
        const bits = cast(size_t) from.size() * 8;
        const magnitudeBits = from.isUnsigned() ? bits : bits - 1;
        return magnitudeBits > mantissa;
    }
    if (fromFloat && toInt)
        return true;
    return false;
}

private extern (D) void reportNarrowing(Loc loc, Type from, Type to)
{
    if (global.params.dppWarnNarrowing)
        warning(loc, "D++ narrowing conversion from `%s` to `%s`; use an explicit `cast` or `to!`",
            from.toChars(), to.toChars());
    else
        error(loc, "D++ narrowing conversion: implicit conversion from `%s` to `%s` loses range or precision; use an explicit `cast` or `to!`, or pass `-Wnarrowing` to warn",
            from.toChars(), to.toChars());
}

private extern (C++) class NarrowingChecker : SemanticTimeTransitiveVisitor
{
    alias visit = SemanticTimeTransitiveVisitor.visit;

    FuncDeclaration func;

    this(FuncDeclaration f)
    {
        this.func = f;
    }

    override void visit(ScopeStatement s)
    {
        if (s.stc & STC.unsafe)
            return;
        if (s.statement)
            s.statement.accept(this);
    }

    override void visit(CastExp e)
    {
        if (e.e1)
            e.e1.accept(this);
        if (!e.implicit || !e.to || !e.e1 || !e.e1.type)
            return;
        if (isNarrowing(e.e1.type, e.to))
            reportNarrowing(e.loc, e.e1.type, e.to);
    }

    // The frontend lowers array subscripts and slice bounds to an implicit
    // integral -> size_t cast. That is required by the language, not a
    // lossy numeric conversion written by the user, so do not diagnose the
    // synthesized outer cast (nested user casts are still checked).
    private void visitIndexOperand(Expression e)
    {
        if (!e)
            return;
        if (auto ce = e.isCastExp())
        {
            if (ce.implicit && ce.to && ce.e1 && ce.e1.type)
            {
                auto from = ce.e1.type.toBasetype();
                auto to = ce.to.toBasetype();
                if (from.isIntegral() && to.isIntegral())
                {
                    ce.e1.accept(this);
                    return;
                }
            }
        }
        e.accept(this);
    }

    override void visit(IndexExp e)
    {
        if (e.e1)
            e.e1.accept(this);
        visitIndexOperand(e.e2);
    }

    override void visit(SliceExp e)
    {
        if (e.e1)
            e.e1.accept(this);
        visitIndexOperand(e.lwr);
        visitIndexOperand(e.upr);
    }
}

extern (D) void dppCheckNarrowing(FuncDeclaration f)
{
    if (!f || !f.fbody || global.params.dppLegacyD)
        return;
    if (f.storage_class & STC.unsafe)
        return;
    if (Module m = f.getModule())
    {
        if (m.dppUnsafe)
            return;
    }
    if (dppNarrowingExemptModule(f))
        return;

    auto checker = new NarrowingChecker(f);
    f.fbody.accept(checker);
}
