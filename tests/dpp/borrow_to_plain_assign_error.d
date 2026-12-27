// EXPECTED_ERROR: cannot assign `borrow` value `view` to plain variable `copy`
module dpp_borrow_to_plain_assign_error;

struct Buffer
{
    int value;
}

void bad()
{
    Buffer local;
    borrow Buffer view = local;
    Buffer copy;
    copy = view;
}
