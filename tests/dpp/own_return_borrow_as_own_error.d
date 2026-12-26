// EXPECTED_ERROR: cannot return `borrow` value `b` as `own`
module dpp_own_return_borrow_as_own_error;

struct Buffer
{
    int value;
}

own Buffer bad(borrow Buffer b)
{
    return b;
}