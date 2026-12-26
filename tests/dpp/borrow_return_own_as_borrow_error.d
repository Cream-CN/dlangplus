// EXPECTED_ERROR: cannot return `own` value `b` as `borrow`
module dpp_borrow_return_own_as_borrow_error;

struct Buffer
{
    int value;
}

borrow Buffer bad(own Buffer b)
{
    return b;
}