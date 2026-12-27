// EXPECTED_ERROR: D++ pure-safe violation: calling `@usegc` function
module dpp_pure_safe_usegc_call_error;

pure @safe @usegc void helper()
{
}

@pure-safe void bad()
{
    helper();
}
