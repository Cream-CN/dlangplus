// FLAGS: -transition
// EXPECTED_WARNING: D++ transition: `@pure-safe` forbids allocating with `new`
module dpp_pure_safe_transition_warning;

@pure-safe void legacyAllocation()
{
    auto p = new int;
}
