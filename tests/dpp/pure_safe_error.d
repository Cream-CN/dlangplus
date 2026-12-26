// EXPECTED_ERROR: `pure` function `dpp_pure_safe_error.bad` cannot access mutable static data
module dpp_pure_safe_error;

int counter;

@pure-safe void bad()
{
    counter++;
}