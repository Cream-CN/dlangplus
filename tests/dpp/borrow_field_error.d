// EXPECTED_ERROR: `borrow` variable `field` must be a local automatic variable
module dpp_borrow_field_error;

struct Buffer
{
    int value;
}

struct Holder
{
    borrow Buffer field;
}

void bad()
{
}
