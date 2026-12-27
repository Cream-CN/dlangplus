module dpp_result_test;

import std.dpp.result;
import core.stdc.stdio : printf;

struct Payload
{
    int value;
}

alias IntResult = Result!(int, string);

void require(bool cond, const(char)* what)
{
    if (!cond)
    {
        printf("FAIL: %s\n", what);
        assert(0);
    }
}

void main()
{
    auto good = IntResult.ok(20);
    auto bad = IntResult.err("boom");

    require(good.isOk && !good.isErr && good.hasValue, "good predicates");
    require(bad.isErr && !bad.isOk && !bad.hasValue, "bad predicates");
}
