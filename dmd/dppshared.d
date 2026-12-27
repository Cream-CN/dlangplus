/**
 * D++ `@safe` shared mutable access checking.
 *
 * Inside `@safe` code, mutable `shared` variables may only be accessed while
 * holding a `synchronized` lock, or through a method call on the shared value
 * (the usual atomic-primitive pattern). Direct reads and writes are rejected.
 * `@unsafe` functions/blocks and `-legacy-d` opt out.
 */

module dmd.dppshared;

import core.stdc.string : strcmp;

import dmd.astcodegen;
import dmd.astenums;
import dmd.declaration;
import dmd.dmodule;
import dmd.dsymbol;
import dmd.errors;
import dmd.expression;
import dmd.func;
import dmd.globals;
import dmd.location;
import dmd.mtype;
import dmd.root.array : peekSlice;
import dmd.safe : isSafe;
import dmd.statement;
import dmd.visitor;

extern (D) void dppCheckShared(FuncDeclaration f)
{
    if (!f || !f.fbody || global.params.dppLegacyD)
        return;
    // Only `@safe` functions get the extra shared-memory protection.
    if (!isSafe(f))
        return;
    if (f.storage_class & STC.unsafe)
        return;

    if (Module m = f.getModule())
    {
        if (m.dppUnsafe)
            return;
        if (dppIsRuntimeOrStdModule(m))
            return;
    }

    auto checker = new SharedChecker(f);
    f.fbody.accept(checker);
}

private extern (D) bool isSharedMutableVar(VarDeclaration v)
{
    if (!v || !v.type)
        return false;
    auto t = v.type;
    if (v.storage_class & STC.shared_)
        return t.isMutable();
    if (!t.isShared())
        return false;
    if (!t.isMutable())
        return false;
    return true;
}

private extern (D) bool isLockRuntimeCall(CallExp e)
{
    FuncDeclaration fd = e.f;
    if (!fd && e.e1)
    {
        if (auto ve = e.e1.isVarExp())
            fd = ve.var.isFuncDeclaration();
    }
    if (!fd || !fd.ident)
        return false;
    const(char)* name = fd.ident.toChars();
    return strcmp(name, "_d_criticalenter2") == 0
        || strcmp(name, "_d_criticalexit") == 0
        || strcmp(name, "_d_monitorenter") == 0
        || strcmp(name, "_d_monitorexit") == 0;
}

private extern (D) bool isLockExitStatement(Statement s)
{
    if (!s)
        return false;
    auto es = s.isExpStatement();
    if (!es || !es.exp)
        return false;
    auto ce = es.exp.isCallExp();
    return ce !is null && isLockRuntimeCall(ce);
}

private extern (C++) class SharedChecker : SemanticTimeTransitiveVisitor
{
    alias visit = SemanticTimeTransitiveVisitor.visit;

    FuncDeclaration func;
    int syncDepth;
    int suppressRead;
    int allowCallee;

    this(FuncDeclaration f)
    {
        this.func = f;
    }

    extern (D) bool inLock() const
    {
        return syncDepth > 0;
    }

    void checkSharedWrite(Expression lhs, const(char)* what)
    {
        if (inLock())
            return;
        if (!lhs)
            return;
        auto v = sharedRoot(lhs);
        if (!v)
            return;
        .error(lhs.loc, "cannot %s shared variable `%s` in `@safe` code without `synchronized`",
            what, v.toChars());
    }

    VarDeclaration sharedRoot(Expression e)
    {
        if (!e)
            return null;
        if (auto ve = e.isVarExp())
        {
            auto v = ve.var.isVarDeclaration();
            if (isSharedMutableVar(v))
                return v;
            return null;
        }
        if (auto dve = e.isDotVarExp())
        {
            auto v = dve.var.isVarDeclaration();
            if (isSharedMutableVar(v))
                return v;
            return sharedRoot(dve.e1);
        }
        if (auto de = e.isDotExp())
            return sharedRoot(de.e1);
        if (auto se = e.isSliceExp())
            return sharedRoot(se.e1);
        if (auto ie = e.isIndexExp())
            return sharedRoot(ie.e1);
        if (auto ce = e.isCastExp())
            return sharedRoot(ce.e1);
        return null;
    }

    override void visit(ScopeStatement s)
    {
        if (s.stc & STC.unsafe)
            return;
        visit(s.statement);
    }

    override void visit(FuncDeclaration f)
    {
        // Nested functions are checked when their own semantic3 finishes.
    }

    override void visit(SynchronizedStatement s)
    {
        ++syncDepth;
        if (s.exp)
            s.exp.accept(this);
        if (s._body)
            s._body.accept(this);
        --syncDepth;
    }

    override void visit(TryFinallyStatement s)
    {
        // `synchronized` statements are lowered by the frontend into a
        // try/finally around `_d_criticalenter2`/`_d_criticalexit` (or the
        // monitor equivalents). Treat the try body as holding the lock.
        if (isLockExitStatement(s.finalbody))
        {
            ++syncDepth;
            if (s._body)
                s._body.accept(this);
            --syncDepth;
            return;
        }
        if (s._body)
            s._body.accept(this);
        if (s.finalbody)
            s.finalbody.accept(this);
    }

    override void visit(AssignExp e)
    {
        checkSharedWrite(e.e1, "assign to");
        ++suppressRead;
        if (e.e1)
            e.e1.accept(this);
        --suppressRead;
        if (e.e2)
            e.e2.accept(this);
    }

    override void visit(BinAssignExp e)
    {
        checkSharedWrite(e.e1, "assign to");
        ++suppressRead;
        if (e.e1)
            e.e1.accept(this);
        --suppressRead;
        if (e.e2)
            e.e2.accept(this);
    }

    override void visit(PreExp e)
    {
        checkSharedWrite(e.e1, "modify");
        ++suppressRead;
        if (e.e1)
            e.e1.accept(this);
        --suppressRead;
    }

    override void visit(PostExp e)
    {
        checkSharedWrite(e.e1, "modify");
        ++suppressRead;
        if (e.e1)
            e.e1.accept(this);
        --suppressRead;
    }

    override void visit(CallExp e)
    {
        // Calls whose receiver is the shared value itself (e.g. atomic
        // operations such as `counter.atomicOp`) are allowed; their argument
        // expressions are still checked normally.
        if (isLockRuntimeCall(e))
            return;
        if (e.e1)
        {
            ++allowCallee;
            e.e1.accept(this);
            --allowCallee;
        }
        if (e.arguments)
        {
            foreach (arg; e.arguments.peekSlice())
                if (arg)
                    arg.accept(this);
        }
    }

    override void visit(VarExp e)
    {
        if (inLock() || suppressRead > 0 || allowCallee > 0)
            return;
        auto v = e.var.isVarDeclaration();
        if (isSharedMutableVar(v))
        {
            .error(e.loc, "cannot read shared variable `%s` in `@safe` code without `synchronized`",
                v.toChars());
        }
    }
}
