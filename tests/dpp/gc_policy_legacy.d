// FLAGS: -legacy-d
module dpp_gc_policy_legacy;

void legacyStyle()
{
    auto p = new int;
    int[] a = new int[4];
}