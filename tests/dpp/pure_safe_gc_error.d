// EXPECTED_ERROR: D++ pure-safe violation: allocating with `new` is not allowed in an `@pure-safe` function
module dpp_pure_safe_gc_error;

@pure-safe void bad()
{
    auto p = new int;
}
