// EXPECTED_ERROR: `borrow` variable `s` must be a local automatic variable
module dpp_borrow_static_error;

struct Buffer
{
    int value;
}

void bad()
{
    static borrow Buffer s;
}
