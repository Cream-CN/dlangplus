/**
 * D++ contract diagnostics: contract conditions whose truth value is a
 * compile-time constant are checked by the compiler. A constant-false
 * precondition or postcondition is rejected immediately instead of only
 * failing at runtime.
 */

module dmd.dppcontracts;

import dmd.astenums;
import dmd.errors;
import dmd.expression;
import dmd.location;
import dmd.optimize : optimize;
import dmd.dinterpret : ctfeInterpret;
import dmd.statement;

private extern (D) void dppCheckCondition(Expression cond, const(char)* which)
{
    if (!cond || !cond.type)
        return;
    auto folded = cond.optimize(WANTvalue);
    if (!folded || folded.isErrorExp())
        return;
    if (folded.isConst() != 1)
        return;
    auto value = folded.ctfeInterpret();
    if (!value || value.isErrorExp())
        return;
    if (auto ie = value.isIntegerExp())
    {
        if (ie.getInteger() == 0)
            .error(cond.loc, "`%s` contract condition `%s` is always false at compile time",
                which, cond.toChars());
    }
}

private extern (D) void dppCheckContractStatement(Statement s, const(char)* which)
{
    if (!s)
        return;
    if (auto cs = s.isCompoundStatement())
    {
        if (cs.statements)
        {
            foreach (st; *cs.statements)
                dppCheckContractStatement(st, which);
        }
        return;
    }
    if (auto ss = s.isScopeStatement())
    {
        dppCheckContractStatement(ss.statement, which);
        return;
    }
    if (auto es = s.isExpStatement())
    {
        if (!es.exp)
            return;
        if (auto ae = es.exp.isAssertExp())
            dppCheckCondition(ae.e1, which);
        else if (es.exp.isHaltExp())
        {
            // In release builds with enabled contracts (-contracts=release),
            // assert(false) is lowered to HaltExp by assert expression semantic.
            .error(es.exp.loc, "`%s` contract condition is always false at compile time", which);
        }
    }
}

/// Check all unconditional contract assertions in `s` (after semantic).
extern (D) void dppCheckConstantContracts(Statement s, const(char)* which)
{
    dppCheckContractStatement(s, which);
}
