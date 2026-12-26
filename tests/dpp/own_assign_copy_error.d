// EXPECTED_ERROR: cannot copy `own` value `a` into non-own variable `plain`
module dpp_own_assign_copy_error;

struct Buffer
{
    int value;
}

void bad()
{
    own Buffer a;
    Buffer plain;
    plain = a;
}