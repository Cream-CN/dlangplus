// EXPECTED_ERROR: `@pure-safe` function `dpp_pure_safe_usegc_conflict_error.bad` cannot also be marked `@usegc`
module dpp_pure_safe_usegc_conflict_error;

@pure-safe @usegc void bad()
{
}
