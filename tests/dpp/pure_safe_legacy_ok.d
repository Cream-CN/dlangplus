// FLAGS: -legacy-d
module dpp_pure_safe_legacy_ok;

@pure-safe void allowedInLegacyD()
{
    auto p = new int;
}
