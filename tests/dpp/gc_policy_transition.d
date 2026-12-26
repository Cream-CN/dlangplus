// FLAGS: -transition
// EXPECTED_WARNING: D++ transition: allocating with `new`
module dpp_gc_policy_transition;

void legacyStyle()
{
    auto p = new int;
}