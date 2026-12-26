// EXPECTED_ERROR: returning `own` value `b` requires an `own` return type
module dpp_own_return_missing_own_error;

struct Buffer
{
    int value;
}

Buffer bad(own Buffer b)
{
    return b;
}