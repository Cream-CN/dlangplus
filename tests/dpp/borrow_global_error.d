// EXPECTED_ERROR: `borrow` variable `g` must be a local automatic variable
module dpp_borrow_global_error;

struct Buffer
{
    int value;
}

borrow Buffer g;

void bad()
{
}
