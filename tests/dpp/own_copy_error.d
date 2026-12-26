// EXPECTED_ERROR: cannot copy `own` value `a` into non-own variable `copy`
module dpp_own_copy_error;

struct Buffer
{
    int value;
}

void bad()
{
    own Buffer a;
    Buffer copy = a;
}