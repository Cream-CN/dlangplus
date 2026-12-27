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


import dmd.arraytypes;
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
import dmd.root.array : peekSlice;
import dmd.statement;
import dmd.tokens;
import dmd.visitor;

private enum Ownership
{
    none,
    own,
    borrow,
}

private bool[Module] dppBorrowDeclsChecked;

private extern (D) void checkBorrowDeclScope(Dsymbols* members)
{
    if (!members)
        return;
    foreach (s; *members)
    {
        if (!s)
            continue;
        if (auto v = s.isVarDeclaration())
        {
            if (!v.isParameter() && ownershipOf(v) == Ownership.borrow)
                .error(v.loc, "`borrow` variable `%s` must be a local automatic variable", v.toChars());
        }
        else if (auto a = s.isAggregateDeclaration())
        {
            if (a.members)
                checkBorrowDeclScope(a.members);
        }
    }
}

private extern (D) void checkModuleBorrowDeclarations(Module m)
{
    if (!m || dppBorrowDeclsChecked.get(m, false))
        return;
    dppBorrowDeclsChecked[m] = true;
    checkBorrowDeclScope(m.members);
}

extern (D) void dppCheckOwnership(FuncDeclaration f)
{
    if (!f || !f.fbody || global.params.dppLegacyD)
        return;
    if (f.storage_class & STC.unsafe)
        return;

    if (Module m = f.getModule())
    {
        if (m.dppUnsafe)
            return;
        if (dppIsRuntimeOrStdModule(m))
            return;
        checkModuleBorrowDeclarations(m);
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

    override void visit(ScopeStatement s)
    {
        // D++: a statement-level `@unsafe { ... }` block opts out of
        // ownership checking for the statements inside it.
        if (s.stc & STC.unsafe)
            return;
        visit(s.statement);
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
        auto directVar = asVariable(init);
        const srcKind = srcVar ? ownershipOf(srcVar) : Ownership.none;
        const callKind = callResultOwnership(init);

        if (dstKind == Ownership.own)
        {
            if (srcVar)
            {
                if (srcKind == Ownership.own)
                {
                    if (directVar is srcVar)
                        markMoved(srcVar, init.loc);
                    else
                        .error(dst.loc, "cannot move a view or field of `own` value `%s` into `own` variable `%s`; move the owned variable itself",
                            srcVar.toChars(), dst.toChars());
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
        else if (srcVar && srcKind == Ownership.borrow)
        {
            .error(dst.loc, "cannot initialize plain variable `%s` from `borrow` value `%s`; declare it `borrow`",
                dst.toChars(), srcVar.toChars());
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
        if (!v.isParameter() && ownershipOf(v) == Ownership.borrow && !isLocalAutomatic(v))
            .error(v.loc, "`borrow` variable `%s` must be a local automatic variable", v.toChars());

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
        auto src = rootVariable(e.e2);
        auto directSrc = asVariable(e.e2);
        const srcKind = src ? ownershipOf(src) : Ownership.none;
        const callKind = callResultOwnership(e.e2);

        if (dstKind == Ownership.own)
        {
            if (src)
            {
                if (srcKind == Ownership.own)
                {
                    if (directSrc is src)
                        markMoved(src, e.loc);
                    else
                        .error(e.loc, "cannot move a view or field of `own` value `%s` into `own` variable `%s`; move the owned variable itself",
                            src.toChars(), dst.toChars());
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
        else if (src && srcKind == Ownership.borrow)
        {
            .error(e.loc, "cannot assign `borrow` value `%s` to plain variable `%s`; declare it `borrow`",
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

    void checkArgument(VarDeclaration param, Expression arg, Loc callLoc)
    {
        const paramKind = ownershipOf(param);
        auto src = rootVariable(arg);
        auto directSrc = asVariable(arg);
        const srcKind = src ? ownershipOf(src) : Ownership.none;
        const callKind = callResultOwnership(arg);

        if (paramKind == Ownership.own)
        {
            if (src)
            {
                if (srcKind == Ownership.own)
                {
                    if (directSrc is src)
                        markMoved(src, callLoc);
                    else
                        .error(callLoc, "cannot move a view or field of `own` value `%s` into `own` parameter `%s`",
                            src.toChars(), param.toChars());
                }
                else if (srcKind == Ownership.borrow)
                {
                    .error(callLoc, "cannot convert `borrow` value `%s` to `own` parameter `%s`",
                        src.toChars(), param.toChars());
                }
                else
                {
                    .error(callLoc, "cannot pass non-own value `%s` to `own` parameter `%s`",
                        src.toChars(), param.toChars());
                }
            }
            else if (callKind == Ownership.borrow)
            {
                .error(callLoc, "cannot pass a `borrow` result to `own` parameter `%s`", param.toChars());
            }
            return;
        }

        if (paramKind == Ownership.borrow)
        {
            if (src)
                return; // lvalues (own, borrow, or plain) can be borrowed
            if (callKind == Ownership.own)
                .error(callLoc, "cannot bind `borrow` parameter `%s` to a temporary `own` result", param.toChars());
            return;
        }

        if (src)
        {
            if (srcKind == Ownership.own)
            {
                .error(callLoc, "cannot copy `own` value `%s` into non-own parameter `%s`; pass it as `borrow` or `own`",
                    src.toChars(), param.toChars());
            }
            else if (srcKind == Ownership.borrow)
            {
                .error(callLoc, "cannot pass `borrow` value `%s` to non-own parameter `%s`; declare the parameter `borrow`",
                    src.toChars(), param.toChars());
            }
        }
        else if (callKind == Ownership.own)
        {
            .error(callLoc, "cannot pass an `own` result to non-own parameter `%s`", param.toChars());
        }
        else if (callKind == Ownership.borrow)
        {
            .error(callLoc, "cannot pass a `borrow` result to non-own parameter `%s`; declare the parameter `borrow`",
                param.toChars());
        }
    }

    override void visit(CallExp e)
    {
        if (e.e1)
            e.e1.accept(this);
        if (e.arguments)
        {
            foreach (arg; e.arguments.peekSlice())
            {
                if (arg)
                    arg.accept(this);
            }
        }

        auto f = e.f;
        if (!f || !f.parameters || !e.arguments)
            return;

        auto args = e.arguments.peekSlice();
        size_t n = args.length < f.parameters.length ? args.length : f.parameters.length;
        foreach (i; 0 .. n)
        {
            auto param = (*f.parameters)[i];
            if (param && args[i])
                checkArgument(param, args[i], e.loc);
        }
    }

    void checkReturn(ReturnStatement s)
    {
        if (!s.exp)
            return;

        auto retVar = rootVariable(s.exp);
        auto directVar = asVariable(s.exp);
        const retKind = retVar ? ownershipOf(retVar) : Ownership.none;
        const callKind = callResultOwnership(s.exp);

        if (returnOwnership == Ownership.own)
        {
            if (retKind == Ownership.borrow)
            {
                .error(s.loc, "cannot return `borrow` value `%s` as `own`", retVar.toChars());
            }
            else if (retKind == Ownership.own)
            {
                if (directVar is retVar)
                    markMoved(retVar, s.loc);
                else if (isLocalAutomatic(retVar))
                    .error(s.loc, "cannot return a view or field of local `own` value `%s` as `own`; return the owned value itself",
                        retVar.toChars());
            }
            else if (callKind == Ownership.borrow)
            {
                .error(s.loc, "cannot return a `borrow` result from an `own`-returning function");
            }
            return;
        }

        if (returnOwnership == Ownership.borrow)
        {
            if (retVar)
            {
                if (retKind == Ownership.own)
                {
                    .error(s.loc, "cannot return `own` value `%s` as `borrow`; return it as `own` or use a `borrow` parameter",
                        retVar.toChars());
                }
                else if (isLocalAutomatic(retVar))
                {
                    .error(s.loc, "cannot return `borrow` of local variable `%s`; it does not outlive the function",
                        retVar.toChars());
                }
            }
            else if (callKind == Ownership.own)
            {
                .error(s.loc, "cannot return a temporary `own` result as `borrow`");
            }
            return;
        }

        if (retKind == Ownership.own)
        {
            .error(s.loc, "returning `own` value `%s` requires an `own` return type", retVar.toChars());
        }
        else if (retKind == Ownership.borrow)
        {
            .error(s.loc, "returning `borrow` value `%s` requires a `borrow` return type", retVar.toChars());
        }
        else if (callKind == Ownership.own)
        {
            .error(s.loc, "returning an `own` result requires an `own` return type");
        }
        else if (callKind == Ownership.borrow)
        {
            .error(s.loc, "returning a `borrow` result requires a `borrow` return type");
        }
    }

    override void visit(ReturnStatement s)
    {
        if (s.exp)
            s.exp.accept(this);
        checkReturn(s);
    }
}