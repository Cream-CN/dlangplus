// EXPECTED_ERROR: requires an `@usegc` context
module dpp_gc_policy_callee_error;

@usegc void allocates()
{
    auto p = new int;
}

void callerWithoutUseGC()
{
    allocates();
}