// EXPECTED_ERROR: D++ no-GC violation: allocating with `new`
module dpp_gc_policy_new_error;

void implicitGC()
{
    auto p = new int;
}