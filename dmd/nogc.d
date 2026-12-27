/**
 * Checks that a function marked `@nogc` does not invoke the Garbage Collector.
 *
 * Specification: $(LINK2 https://dlang.org/spec/function.html#nogc-functions, No-GC Functions)
 *
 * Copyright:   Copyright (C) 1999-2026 by The D Language Foundation, All Rights Reserved
 * Authors:     $(LINK2 https://www.digitalmars.com, Walter Bright)
 * License:     $(LINK2 https://www.boost.org/LICENSE_1_0.txt, Boost License 1.0)
 * Source:      $(LINK2 https://github.com/dlang/dmd/blob/master/compiler/src/dmd/nogc.d, _nogc.d)
 * Documentation:  https://dlang.org/phobos/dmd_nogc.html
 * Coverage:    https://codecov.io/gh/dlang/dmd/src/master/compiler/src/dmd/nogc.d
 */

module dmd.nogc;

import core.stdc.stdio;

import dmd.aggregate;
import dmd.arraytypes;
import dmd.astenums;
import dmd.attrib;
import dmd.common.outbuffer;
import dmd.declaration;
import dmd.dmodule;
import dmd.dscope;
import dmd.dsymbol : PASS, Dsymbol;
import dmd.dtemplate : isDsymbol;
import dmd.errors;
import dmd.escape;
import dmd.expression;
import dmd.expressionsem;
import dmd.func;
import dmd.funcsem : isRootTraitsCompilesScope;
import dmd.globals;
import dmd.id;
import dmd.identifier;
import dmd.init;
import dmd.location;
import dmd.mtype;
import dmd.rootobject : RootObject, DYNCAST;
import dmd.semantic2;
import dmd.semantic3;
import dmd.tokens;
import dmd.typesem : unqualify, toBasetype;
import dmd.visitor;
import dmd.visitor.postorder;

/**************************************
 * Look for GC-allocations
 */
extern (C++) final class NOGCVisitor : StoppableVisitor
{
    alias visit = typeof(super).visit;
public:
    FuncDeclaration f;
    Scope* sc;
    bool checkOnly;     // don't print errors
    bool err;
    bool nogcExceptions; // -preview=dip1008 enabled

    extern (D) this(FuncDeclaration f, Scope* sc) scope @safe
    {
        this.f = f;
        this.sc = sc;
    }

    void doCond(Expression exp)
    {
        if (exp)
            walkPostorder(exp, this);
    }

    override void visit(Expression e)
    {
    }

    override void visit(DeclarationExp e)
    {
        // Note that, walkPostorder does not support DeclarationExp today.
        void visitDecl(Dsymbol d)
        {
            if (VarDeclaration v = d.isVarDeclaration())
            {
                if (!(v.storage_class & STC.manifest) && !v.isDataseg() && v._init && !v.isCsymbol())
                {
                    if (ExpInitializer ei = v._init.isExpInitializer())
                    {
                        doCond(ei.exp);
                    }
                }
            }
            else if (AttribDeclaration ad = d.isAttribDeclaration())
            {
                // Don't recurse into anonymous declarations (unions/structs)
                // as their members aren't meant to be processed here
                if (ad.isAnonDeclaration())
                    return;
                if (ad.decl)
                {
                    foreach (s; *ad.decl)
                        visitDecl(s);
                }
            }
        }
        visitDecl(e.declaration);
    }

    /**
     * Register that expression `e` requires the GC
     * Params:
     *   e = expression that uses GC
     *   msg = error message when `e` is used in a `@nogc` function.
     * Returns: `true` if `err` was set, `false` if it's not in a `@nogc` and not checkonly (-betterC)
     */
    private bool setGC(Expression e, const(char)* msg)
    {
        if (sc.debug_)
            return false;
        if (!global.params.dppLegacyD && dppIsPureSafeContext(sc, f))
        {
            dppCheckPureSafeNoGC(e.loc, msg);
            err = !global.params.dppTransition;
            return true;
        }
        if (!global.params.dppLegacyD && dppHasUseGC(sc, f))
        {
            dppMarkUseGC(f);
            return false;
        }
        if (dppCheckNoGC(e.loc, msg))
        {
            err = !global.params.dppTransition;
            return true;
        }
        if (checkOnly)
        {
            err = true;
            return true;
        }
        if (sc.setGC(f, e.loc, msg))
        {
            error(e.loc, "%s causes a GC allocation in `@nogc` %s `%s`", msg, f.kind(), f.toChars());
            err = true;
            return true;
        }
        return false;
    }

    /**
     * D++ default no-GC enforcement for explicit GC operations in a function
     * body. Returns true when the operation has been handled (error or
     * transition warning), so the legacy `@nogc` message must not be emitted.
     */
    private bool dppCheckNoGC(Loc loc, const(char)* msg)
    {
        if (!dppRequiresNoGC(sc, f))
            return false;

        const action = msg ? msg : "this operation";

        if (global.params.dppPackageNoGC)
        {
            error(loc, "D++ no-GC violation: %s is not allowed in a package declaring the `no-gc` capability", action);
        }
        else if (global.params.dppTransition)
        {
            warning(loc, "D++ transition: %s is not allowed in no-GC context and will become an error; add `@usegc` to the enclosing function or block, or use `-legacy-d`", action);
        }
        else
        {
            error(loc, "D++ no-GC violation: %s is not allowed in no-GC context; add `@usegc` to the enclosing function or block, or use `-legacy-d`", action);
        }
        return true;
    }

    override void visit(CallExp e)
    {
        import dmd.id : Id;
        import core.stdc.stdio : printf;
        if (!e.f)
            return;

        // Treat lowered hook calls as their original expressions.
        auto fd = stripHookTraceImpl(e.f);
        if (fd.ident == Id._d_arraysetlengthT)
        {
            if (setGC(e, "setting this array's `length`"))
                return;
            f.printGCUsage(e.loc, "setting `length` may cause a GC allocation");
        }
    }

    override void visit(ArrayLiteralExp e)
    {
        const dim = e.elements ? e.elements.length : 0;
        if (e.type.toBasetype().isTypeSArray() || dim == 0 || e.onstack)
            return;
        if (setGC(e, "this array literal"))
            return;

        if (checkArrayLiteralEscape(*sc, e, false))
        {
            err = true;
            return;
        }

        if (!global.params.useGC)
        {
            if (!checkOnly)
            {
                version (IN_GCC)
                    error(e.loc, "this array literal requires the GC and cannot be used with `???`");
                else
                    error(e.loc, "this array literal requires the GC and cannot be used with `-betterC`");
            }
            err = true;
            return;
        }

        if (!lowerArrayLiteral(e, sc))
        {
            err = true;
            return;
        }

        f.printGCUsage(e.loc, "array literal may cause a GC allocation");
    }

    override void visit(AssocArrayLiteralExp e)
    {
        if (!e.keys.length)
            return;
        if (setGC(e, "this associative array literal"))
            return;
        f.printGCUsage(e.loc, "associative array literal may cause a GC allocation");
    }

    override void visit(NewExp e)
    {
        if (e.placement)
            return;     // placement new doesn't use the GC
        if (e.member && e.member !is f && !e.member.isNogc() && sc.setGC(f, e.loc, null))
        {
            // @nogc-ness is already checked in NewExp::semantic
            return;
        }
        if (e.onstack)
            return;
        if (nogcExceptions && e.thrownew)
            return;                     // separate allocator is called for this, not the GC

        if (setGC(e, "allocating with `new`"))
            return;
        f.printGCUsage(e.loc, "`new` causes a GC allocation");
    }

    override void visit(DeleteExp e)
    {
        if (VarExp ve = e.e1.isVarExp())
        {
            VarDeclaration v = ve.var.isVarDeclaration();
            if (v && v.onstack)
                return; // delete for scope allocated class object
        }

        // Semantic should have already handled this case.
        assert(0);
    }

    override void visit(IndexExp e)
    {
        Type t1b = e.e1.type.toBasetype();
        if (e.modifiable && t1b.ty == Taarray)
        {
            if (setGC(e, "assigning this associative array element"))
                return;
            f.printGCUsage(e.loc, "assigning an associative array element may cause a GC allocation");
        }
    }

    override void visit(AssignExp e)
    {
        if (e.e1.op == EXP.arrayLength)
        {
            if (setGC(e, "setting this array's `length`"))
                return;
            f.printGCUsage(e.loc, "setting `length` may cause a GC allocation");
        }
    }

    override void visit(CatAssignExp e)
    {
        if (checkOnly)
        {
            err = true;
            return;
        }
        if (setGC(e, "appending to this array with operator `~=`"))
            return;
        f.printGCUsage(e.loc, "operator `~=` may cause a GC allocation");
    }

    override void visit(CatExp e)
    {
        if (setGC(e, "concatenating with operator `~`"))
            return;
        f.printGCUsage(e.loc, "operator `~` may cause a GC allocation");
    }
}

Expression checkGC(Expression e, Scope* sc)
{
    // printf("%s checkGC(%s)\n", e.loc.toChars, e.toChars);
    if (e.gcPassDone || sc.ctfeBlock || sc.ctfe || sc.intypeof == 1 || !sc.func)
        return e;

    /* If betterC, allow GC to happen in non-CTFE code.
     * Just don't generate code for it.
     * Detect non-CTFE use of the GC in betterC code.
     */
    const betterC = !global.params.useGC;
    FuncDeclaration f = sc.func;
    scope NOGCVisitor gcv = new NOGCVisitor(f, sc);
    gcv.checkOnly = betterC && (f.type.isTypeFunction().isNogc || f.nogcInprocess);
    gcv.nogcExceptions = sc.previews.dip1008;
    walkPostorder(e, gcv);
    e.gcPassDone = true;

    if (!gcv.err)
        return e;

    if (!betterC)
        return ErrorExp.get();

    // Allow ctfe to use the gc code, but don't let it into the runtime
    f.skipCodegen = true;
    return e;
}

/// Returns: whether GC usage inside `fd` should be printed for the -vgc flag
extern (D) bool vgcEnabled(FuncDeclaration fd)
{
    if (!global.params.v.gc)
        return false;

    Module m = fd.getModule();
    return (m && m.isRoot() && !fd.inUnittest());
}

extern (D) void printGCUsage(FuncDeclaration fd, Loc loc, const(char)* warn)
{
    if (vgcEnabled(fd))
        message(loc, "vgc: %s", warn);
}

/**
 * Removes `_d_HookTraceImpl` if found from `fd`.
 * This is needed to be able to find hooks that are called though the hook's `*Trace` wrapper.
 * Parameters:
 *  fd = The function declaration to remove `_d_HookTraceImpl` from
 */
private FuncDeclaration stripHookTraceImpl(FuncDeclaration fd)
{
    import dmd.id : Id;
    import dmd.dsymbol : Dsymbol;

    if (fd.ident != Id._d_HookTraceImpl)
        return fd;

    // Get the Hook from the second template parameter
    auto templateInstance = fd.parent.isTemplateInstance;
    RootObject hook = (*templateInstance.tiargs)[1];
    Dsymbol s = hook.isDsymbol();
    assert(s, "Expected _d_HookTraceImpl's second template parameter to be an alias to the hook!");
    return s.isFuncDeclaration;
}

/**************************************
 * The function is doing something that may allocate with the GC,
 * so mark it as not nogc (not no-how).
 *
 * Params:
 *     sc = scope that the GC action is in
 *     fd = function
 *     loc = location of GC action
 *     fmt = format string for error message. Must include "%s `%s`" for the function kind and name.
 *     args = arguments to format string
 *
 * Returns:
 *      true if function is marked as @nogc, meaning a user error occurred
 */
extern (D) bool setGC(Scope* sc, FuncDeclaration fd, Loc loc, const(char)* fmt, RootObject[] args...)
{
    //printf("setGC() %s\n", toChars());
    if (fd.nogcInprocess && fd.semanticRun < PASS.semantic3 && fd._scope)
    {
        fd.semantic2(fd._scope);
        fd.semantic3(fd._scope);
    }

    if (sc && isRootTraitsCompilesScope(sc)) // __traits(compiles, x)
    {
        if (sc.func.isNogcBypassingInference())
        {
            // Message wil be gagged, but still call error() to update global.errors and for
            // -verrors=spec
            string action = AttributeViolation(loc, fmt, args).action;
            .error(loc, "%.*s is not allowed in a `@nogc` function", action.fTuple.expand);
            return true;
        }
        return false;
    }

    if (fd.nogcInprocess)
    {
        fd.nogcInprocess = false;
        if (fmt)
            fd.nogcViolation = new AttributeViolation(loc, fmt, args); // action that requires GC
        else if (args.length > 0)
        {
            if (auto sa = args[0].isDsymbol())
            {
                if (FuncDeclaration fd2 = sa.isFuncDeclaration())
                {
                    fd.nogcViolation = new AttributeViolation(loc, fd2); // call to non-@nogc function
                }
            }
        }

        fd.type.toTypeFunction().isNogc = false;
        if (fd.fes)
            sc.setGC(fd.fes.func, Loc.init, null, null);
    }
    else if (fd.isNogc())
        return true;
    return false;
}

/**************************************
 * The function calls non-`@nogc` function f, mark it as not nogc.
 * Params:
 *     sc = scope that the GC action is in
 *     fd = function doing the call
 *     f = function being called
 * Returns:
 *      true if function is marked as @nogc, meaning a user error occurred
 */
extern (D) bool setGCCall(Scope* sc, FuncDeclaration fd, FuncDeclaration f)
{
    return sc.setGC(fd, fd.loc, null, f);
}

private __gshared bool[FuncDeclaration] dppFunctionsUsingGC;

private void dppMarkUseGC(FuncDeclaration f)
{
    if (f)
        dppFunctionsUsingGC[f] = true;
}

/**
 * Returns true if `sc` / `f` is explicitly inside a D++ `@usegc` context.
 */
extern (D) bool dppHasUseGC(Scope* sc, FuncDeclaration f)
{
    if (f && (f.storage_class & STC.usegc))
        return true;
    for (Scope* s = sc; s; s = s.enclosing)
    {
        if (s.stc & STC.usegc)
            return true;
    }
    return false;
}

/**
 * Returns true if `sc` / `f` is inside a D++ `@pure-safe` function or block.
 * `@pure-safe` is strict: it forbids GC allocations even inside an `@usegc`
 * or `@unsafe` block, because its contract excludes allocation entirely.
 */
extern (D) bool dppIsPureSafeContext(Scope* sc, FuncDeclaration f)
{
    if (f && (f.storage_class & STC.puresafe))
        return true;
    for (Scope* s = sc; s; s = s.enclosing)
    {
        if (s.stc & STC.puresafe)
            return true;
    }
    return false;
}

/**
 * Emit the D++ diagnostic for a GC operation forbidden by `@pure-safe`.
 * Returns true when the operation has been handled (error, or warning under
 * `-transition`).
 */
private bool dppCheckPureSafeNoGC(Loc loc, const(char)* msg)
{
    const action = msg ? msg : "this operation";
    if (global.params.dppPackageNoGC)
    {
        error(loc, "D++ no-GC violation: %s is not allowed in a package declaring the `no-gc` capability", action);
    }
    else if (global.params.dppTransition)
    {
        warning(loc, "D++ transition: `@pure-safe` forbids %s and will become an error; remove the GC operation or the `@pure-safe` attribute", action);
    }
    else
    {
        error(loc, "D++ pure-safe violation: %s is not allowed in an `@pure-safe` function; remove the GC operation or the `@pure-safe` attribute", action);
    }
    return true;
}

/**
 * Reject contradictory D++ attributes on a function (`@pure-safe @usegc`).
 */
extern (D) void dppCheckPureSafeAttributes(FuncDeclaration f)
{
    if (!f || global.params.dppLegacyD)
        return;
    if ((f.storage_class & STC.puresafe) && (f.storage_class & STC.usegc))
    {
        error(f.loc, "`@pure-safe` function `%s` cannot also be marked `@usegc`; `@pure-safe` forbids GC allocation",
            f.toPrettyChars());
    }
}

/**
 * Compiler runtime and standard library modules are compiled with legacy GC
 * rules until they are audited for D++ ownership annotations.
 */
private bool dppIsRuntimeModule(FuncDeclaration f)
{
    if (!f)
        return false;
    return dppIsRuntimeOrStdModule(f.getModule());
}

/**
 * Returns true if a GC operation in `f` (under `sc`) is rejected/warned by the
 * D++ default no-GC policy.
 */
extern (D) bool dppIsUnsafeScope(Scope* sc, FuncDeclaration f)
{
    if (f && (f.storage_class & STC.unsafe))
        return true;
    if (f)
    {
        Module m = f.getModule();
        if (m && m.dppUnsafe)
            return true;
    }
    for (Scope* s = sc; s; s = s.enclosing)
    {
        if (s.stc & STC.unsafe)
            return true;
    }
    return false;
}

extern (D) bool dppRequiresNoGC(Scope* sc, FuncDeclaration f)
{
    if (global.params.dppLegacyD)
        return false;
    if (!f)
        return false;
    if (global.params.dppPackageNoGC)
        return true;
    if (dppIsUnsafeScope(sc, f))
        return false;
    if (dppHasUseGC(sc, f))
        return false;
    if (dppIsRuntimeModule(f))
        return false;
    return true;
}

/**
 * Check a call from `sc` / `sc.func` to an `@usegc` callee.
 * Returns false if an error was emitted.
 */
extern (D) bool dppCallAllowsUseGC(FuncDeclaration callee, Scope* sc, Loc loc)
{
    if (global.params.dppLegacyD)
        return true;
    if (!(callee.storage_class & STC.usegc))
        return true;

    FuncDeclaration caller = sc ? sc.func : null;
    if (dppIsPureSafeContext(sc, caller))
    {
        if (global.params.dppPackageNoGC)
        {
            error(loc, "D++ no-GC violation: package declares the `no-gc` capability, so calling `@usegc` %s `%s` is not allowed",
                callee.kind(), callee.toPrettyChars());
            return false;
        }
        if (global.params.dppTransition)
        {
            warning(loc, "D++ transition: `@pure-safe` forbids calling `@usegc` %s `%s` and will become an error; remove the call or the `@pure-safe` attribute",
                callee.kind(), callee.toPrettyChars());
            return true;
        }
        error(loc, "D++ pure-safe violation: calling `@usegc` %s `%s` is not allowed from an `@pure-safe` function; remove the GC call or the `@pure-safe` attribute",
            callee.kind(), callee.toPrettyChars());
        return false;
    }
    if (global.params.dppPackageNoGC)
    {
        error(loc, "D++ no-GC violation: package declares the `no-gc` capability, so calling `@usegc` %s `%s` is not allowed",
            callee.kind(), callee.toPrettyChars());
        return false;
    }
    if (dppIsUnsafeScope(sc, caller))
        return true;
    if (dppHasUseGC(sc, caller))
    {
        dppMarkUseGC(caller);
        return true;
    }
    if (dppIsRuntimeModule(caller))
        return true;

    if (global.params.dppTransition)
    {
        warning(loc, "D++ transition: calling `@usegc` %s `%s` from no-GC context will become an error; add `@usegc` to the caller or block, or use `-legacy-d`",
            callee.kind(), callee.toPrettyChars());
        return true;
    }

    error(loc, "D++ no-GC violation: calling `@usegc` %s `%s` requires an `@usegc` context; add `@usegc` to the caller or block, or use `-legacy-d`",
        callee.kind(), callee.toPrettyChars());
    return false;
}

/**
 * Called after a function body has been analyzed. Implements
 * `-warn-redundant-usegc`.
 */
extern (D) void dppCheckRedundantUseGC(FuncDeclaration f)
{
    if (!f)
        return;

    const used = dppFunctionsUsingGC.get(f, false);
    if (used)
        dppFunctionsUsingGC.remove(f);

    if (global.params.dppLegacyD)
        return;
    if (global.params.dppManifestPresent && f.fbody &&
        (f.storage_class & STC.usegc))
    {
        if (global.params.dppPackageNoGC)
            error(f.loc, "`@usegc` is not allowed in package declaring the `no-gc` capability");
        else if (!global.params.dppPackageNeedsUseGC)
            error(f.loc, "`@usegc` requires the `needs-usegc` capability to be declared in dpp.toml");
    }
    if (!global.params.dppWarnRedundantUseGC)
        return;
    if (dppIsUnsafeScope(null, f))
        return;
    if (!(f.storage_class & STC.usegc))
        return;
    if (!f.fbody || used)
        return;

    warning(f.loc, "`@usegc` on %s `%s` is redundant: no GC operation or `@usegc` call was found",
        f.kind(), f.toPrettyChars());
}

bool isNogc(FuncDeclaration fd)
{
    //printf("isNogc() %s, inprocess: %d\n", toChars(), !!(flags & FUNCFLAG.nogcInprocess));
    if (fd.nogcInprocess)
        setGC(null, fd, fd.loc, null);
    return fd.type.toTypeFunction().isNogc;
}

extern (D) bool isNogcBypassingInference(FuncDeclaration fd)
{
    return !fd.nogcInprocess && fd.isNogc();
}
