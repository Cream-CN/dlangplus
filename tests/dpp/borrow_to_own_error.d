// EXPECTED_ERROR: cannot convert `borrow` value `view` to `own`
module dpp_borrow_to_own_error;

struct Buffer
{
    int value;
}

void bad()
{
    own Buffer a;
    borrow Buffer view = a;
    own Buffer stolen = view;
}