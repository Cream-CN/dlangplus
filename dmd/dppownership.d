/**
 * D++ basic ownership type checking (`own` / `borrow`).
 *
 * This is an intentionally conservative first pass:
 * - `own` values can be moved into another `own` variable/parameter;
 * - using an `own` variable after it has been moved is an error;
 * - `own` values cannot be implicitly copied into non-own variables;
 * - `borrow` values cannot be converted to `own`.
 */

module dmd.dppownership;

import core.stdc.string : strcmp, strncmp;

import dmd.astcodegen;
import dmd.astenums;
import dmd.declaration;
import dmd.dmodule;
import dmd.dsymbol;
import dmd.errors;
import dmd.expression;
import dmd.func;
import dmd.globals;
import dmd.init;
import dmd.location;
import dmd.mtype;
import dmd.statement;
import dmd.tokens;
import dmd.visitor;

private enum Ownership
{
    none,
    own,
    borrow,
}

extern (D) void dppCheckOwnership(FuncDeclaration f)
{
    if (!f || !f.fbody || global.params.dppLegacyD)
        return;

    if (Module m = f.getModule())
    {
        const(char)* name = m.toChars();
        static immutable string[] prefixes = ["std.", "core.", "rt.", "ldc.", "etc."];
        foreach (prefix; prefixes)
        {
            if (strncmp(name, prefix.ptr, prefix.length) == 0)
                return;
        }
        if (strcmp(name, "object") == 0)
            return;
    }

    auto checker = new OwnershipChecker(f);
    f.fbody.accept(checker);
}

private extern (D) Ownership ownershipOf(VarDeclaration v)
{
    if (!v)
        return Ownership.none;
    if (v.storage_class & STC.own)
        return Ownership.own;
    if (v.storage_class & STC.borrow)
        return Ownership.borrow;
    return Ownership.none;
}

private extern (D) VarDeclaration asVariable(Expression e)
{
    if (!e)
        return null;
    if (auto ve = e.isVarExp())
        return ve.var.isVarDeclaration();
    return null;
}

/**
 * Find the underlying variable of a simple view expression:
 * `v`, `v[i]`, `v[a .. b]`, `cast(...) v`, `&v`, `v.field`.
 */
private extern (D) VarDeclaration rootVariable(Expression e)
{
    if (!e)
        return null;
    if (auto ve = e.isVarExp())
        return ve.var.isVarDeclaration();
    if (auto se = e.isSliceExp())
        return rootVariable(se.e1);
    if (auto ie = e.isIndexExp())
        return rootVariable(ie.e1);
    if (auto ce = e.isCastExp())
        return rootVariable(ce.e1);
    if (auto ae = e.isAddrExp())
        return rootVariable(ae.e1);
    if (auto de = e.isDotExp())
        return rootVariable(de.e1);
    return null;
}

/**
 * Return the ownership kind of the result of a call expression, if it is
 * known from the callee's declared return ownership.
 */
private extern (D) Ownership callResultOwnership(Expression e)
{
    if (!e)
        return Ownership.none;
    if (auto ce = e.isCallExp())
    {
        if (auto f = ce.f)
        {
            if (f.storage_class & STC.own)
                return Ownership.own;
            if (f.storage_class & STC.borrow)
                return Ownership.borrow;
        }
    }
    return Ownership.none;
}

private extern (D) Expression unwrapInitializer(Expression e)
{
    while (e)
    {
        if (auto ce = e.isConstructExp())
        {
            e = ce.e2;
            continue;
        }
        if (auto be = e.isBlitExp())
        {
            e = be.e2;
            continue;
        }
        if (auto ae = e.isAssignExp())
        {
            if (ae.op == EXP.assign)
            {
                e = ae.e2;
                continue;
            }
        }
        break;
    }
    return e;
}

private extern (D) bool isLocalAutomatic(VarDeclaration v)
{
    return v && !v.isParameter() && !v.isDataseg();
}

private extern (C++) class OwnershipChecker : SemanticTimeTransitiveVisitor
{
    alias visit = SemanticTimeTransitiveVisitor.visit;

    FuncDeclaration func;
    Ownership returnOwnership;
    bool[VarDeclaration] moved;

    this(FuncDeclaration f)
    {
        this.func = f;
        this.returnOwnership = ownershipFromStc(f.storage_class);
    }

    static Ownership ownershipFromStc(STC stc)
    {
        if (stc & STC.own)
            return Ownership.own;
        if (stc & STC.borrow)
            return Ownership.borrow;
        return Ownership.none;
    }

    bool isMoved(VarDeclaration v)
    {
        return v !is null && moved.get(v, false);
    }

    void markMoved(VarDeclaration v, Loc loc)
    {
        if (!v)
            return;
        if (moved.get(v, false))
        {
            .error(loc, "use of moved `own` value `%s`", v.toChars());
            return;
        }
        moved[v] = true;
    }

    /**
     * Check the ownership relationship between a declaration `dst` and its
     * initializer `init`. The initializer expression has already been
     * traversed, so moving from it here does not trigger use-after-move.
     */
    void checkInitialization(VarDeclaration dst, Expression init)
    {
        if (!init)
            return;

        const dstKind = ownershipOf(dst);
        auto srcVar = rootVariable(init);
        const srcKind = srcVar ? ownershipOf(srcVar) : Ownership.none;
        const callKind = callResultOwnership(init);

        if (dstKind == Ownership.own)
        {
            if (srcVar)
            {
                if (srcKind == Ownership.own)
                {
                    markMoved(srcVar, init.loc);
                }
                else if (srcKind == Ownership.borrow)
                {
                    .error(dst.loc, "cannot convert `borrow` value `%s` to `own`", srcVar.toChars());
                }
                else
                {
                    .error(dst.loc, "cannot initialize `own` variable `%s` from non-own value `%s`; use `move` or make the source `own`",
                        dst.toChars(), srcVar.toChars());
                }
                return;
            }
            if (callKind == Ownership.borrow)
                .error(dst.loc, "cannot initialize `own` variable `%s` from a `borrow` result", dst.toChars());
            return;
        }

        if (dstKind == Ownership.borrow)
        {
            if (srcVar)
            {
                // Borrowing an `own`, `borrow`, or plain lvalue is allowed;
                // it does not move the source.
                return;
            }
            if (callKind == Ownership.own)
                .error(dst.loc, "cannot bind `borrow` variable `%s` to a temporary `own` result", dst.toChars());
            return;
        }

        // Non-own destination: copying/moving an owned value into it would
        // either duplicate ownership or silently drop it.
        if (srcVar && srcKind == Ownership.own)
        {
            .error(dst.loc, "cannot copy `own` value `%s` into non-own variable `%s`; use `own` or `borrow`",
                srcVar.toChars(), dst.toChars());
        }
        else if (!srcVar && callKind == Ownership.own)
        {
            .error(dst.loc, "cannot initialize non-own variable `%s` with an `own` result", dst.toChars());
        }
        else if (!srcVar && callKind == Ownership.borrow)
        {
            .error(dst.loc, "cannot initialize plain variable `%s` with a `borrow` result; declare it `borrow`",
                dst.toChars());
        }
    }

    override void visit(FuncDeclaration f)
    {
        // Nested functions are checked when their own semantic3 finishes.
    }

    override void visit(VarDeclaration v)
    {
        if (!v._init)
            return;

        if (auto ei = v._init.isExpInitializer())
        {
            auto init = unwrapInitializer(ei.exp);
            if (init)
                init.accept(this);
            checkInitialization(v, init);
        }
        else
        {
            v._init.accept(this);
        }
    }

    override void visit(DeclarationExp e)
    {
        if (auto v = e.declaration.isVarDeclaration())
            v.accept(this);
        // Other declarations (nested functions, aliases, ...) do not declare
        // ownership-carrying local variables handled by this pass.
    }

    override void visit(ExpStatement s)
    {
        if (s.exp)
            s.exp.accept(this);
    }

    override void visit(CompoundDeclarationStatement s)
    {
        if (s.statements)
        {
            foreach (sx; *s.statements)
            {
                if (sx)
                    sx.accept(this);
            }
        }
    }

    override void visit(VarExp e)
    {
        if (auto v = e.var.isVarDeclaration())
        {
            if (isMoved(v))
                .error(e.loc, "use of moved `own` value `%s`", v.toChars());
        }
    }

    override void visit(AssignExp e)
    {
        // Traverse children first so the source of a move is still valid.
        if (e.e1)
            e.e1.accept(this);
        if (e.e2)
            e.e2.accept(this);

        auto dst = rootVariable(e.e1);
        if (!dst)
            return;

        const dstKind = ownershipOf(dst);
        auto src = asVariable(e.e2);
        const srcKind = src ? ownershipOf(src) : Ownership.none;
        const callKind = callResultOwnership(e.e2);

        if (dstKind == Ownership.own)
        {
            if (src)
            {
                if (srcKind == Ownership.own)
                {
                    markMoved(src, e.loc);
                }
                else if (srcKind == Ownership.borrow)
                {
                    .error(e.loc, "cannot convert `borrow` value `%s` to `own`", src.toChars());
                }
                else
                {
                    .error(e.loc, "cannot assign non-own value `%s` to `own` variable `%s`",
                        src.toChars(), dst.toChars());
                }
            }
            else if (callKind == Ownership.borrow)
            {
                .error(e.loc, "cannot assign a `borrow` result to `own` variable `%s`", dst.toChars());
            }
            return;
        }

        if (dstKind == Ownership.borrow)
        {
            if (src)
                return; // borrowing/rebinding a view is allowed
            if (callKind == Ownership.own)
                .error(e.loc, "cannot bind `borrow` variable `%s` to a temporary `own` result", dst.toChars());
            return;
        }

        if (src && srcKind == Ownership.own)
        {
            .error(e.loc, "cannot copy `own` value `%s` into non-own variable `%s`; use `own` or `borrow`",
                src.toChars(), dst.toChars());
        }
        else if (callKind == Ownership.own)
        {
            .error(e.loc, "cannot assign an `own` result to non-own variable `%s`", dst.toChars());
        }
        else if (callKind == Ownership.borrow)
        {
            .error(e.loc, "cannot assign a `borrow` result to plain variable `%s`; declare it `borrow`", dst.toChars());
        }
    }
}