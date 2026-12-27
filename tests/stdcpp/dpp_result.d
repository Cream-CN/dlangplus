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
    require(good.unwrap() == 20, "unwrap");

    auto successValue = IntResult.success(7);
    require(successValue.expect("must hold a value") == 7, "expect");
    auto failureValue = IntResult.failure("failed");
    require(failureValue.unwrapErr() == "failed", "unwrapErr");

    require(bad.unwrapOr(7) == 7, "unwrapOr err");
    require(good.unwrapOr(7) == 20, "unwrapOr ok");
    require(bad.unwrapOrElse((string e) => cast(int) e.length) == 4, "unwrapOrElse");
    require(good.unwrapOrElse((string e) => -1) == 20, "unwrapOrElse ok");

    auto mapped = good.map((int x) => x + 1);
    require(mapped.isOk && mapped.unwrap() == 21, "map ok");
    require(bad.map((int x) => x + 1).isErr, "map err");

    auto mappedErr = bad.mapErr((string e) => cast(int) e.length);
    require(mappedErr.isErr && mappedErr.unwrapErr() == 4, "mapErr err");
    require(good.mapErr((string e) => cast(int) e.length).unwrap() == 20, "mapErr ok");

    auto chained = good
        .map((int x) => x + 1)
        .andThen((int x) => x == 21 ? IntResult.ok(x * 2) : IntResult.err("bad"));
    require(chained.isOk && chained.unwrap() == 42, "andThen chain");
    auto failedChain = bad.andThen((int x) => IntResult.ok(x * 2));
    require(failedChain.isErr && failedChain.unwrapErr() == "boom", "andThen err");

    auto recovered = bad.orElse((string e) => IntResult.ok(cast(int) e.length));
    require(recovered.isOk && recovered.unwrap() == 4, "orElse recover");
    require(good.orElse((string e) => IntResult.ok(-1)).unwrap() == 20, "orElse ok");

    require(good.match((int x) => x * 2, (string e) => -1) == 40, "match ok");
    require(bad.match((int x) => x * 2, (string e) => -1) == -1, "match err");

    int seen = 0;
    good.matchVoid((int x) { seen = x; }, (string e) { seen = -1; });
    require(seen == 20, "matchVoid ok");
    bad.matchVoid((int x) { seen = x; }, (string e) { seen = -1; });
    require(seen == -1, "matchVoid err");

    auto payload = Result!(Payload, int).ok(Payload(3))
        .map((Payload p) => Payload(p.value + 1));
    require(payload.unwrap().value == 4, "payload map");

    require(isResult!IntResult, "isResult true");
    require(!isResult!int, "isResult false");

    printf("DPP_RESULT_ALL_OK\n");
}
