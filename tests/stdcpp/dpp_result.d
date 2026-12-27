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

    auto successValue = IntResult.success(7);
    require(successValue.expect("must hold a value") == 7, "expect");
    auto failureValue = IntResult.failure("failed");
    require(failureValue.unwrapErr() == "failed", "unwrapErr");

    require(bad.unwrapOr(7) == 7, "unwrapOr err");
    require(good.unwrapOr(7) == 20, "unwrapOr ok");
    require(bad.unwrapOrElse((string e) => cast(int) e.length) == 4, "unwrapOrElse");
    require(good.unwrapOrElse((string e) => -1) == 20, "unwrapOrElse ok");
}
