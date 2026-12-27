// EXPECTED_ERROR: cannot initialize plain variable `copy` from `borrow` value `view`
module dpp_borrow_to_plain_init_error;

struct Buffer
{
    int value;
}

void bad()
{
    Buffer local;
    borrow Buffer view = local;
    Buffer copy = view;
}
