// EXPECTED_ERROR: D++ pure-safe violation: allocating with `new` is not allowed in an `@pure-safe` function
module dpp_pure_safe_unsafe_block_error;

@pure-safe void bad()
{
    @unsafe {
        auto p = new int;
    }
}
