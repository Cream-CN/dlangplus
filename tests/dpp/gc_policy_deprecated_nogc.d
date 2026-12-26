// FLAGS: -Wdeprecated-nogc
// EXPECTED_WARNING: `@nogc` is deprecated in D++
module dpp_gc_policy_deprecated_nogc;

@nogc void oldStyle()
{
}