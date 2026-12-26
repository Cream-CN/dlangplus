// EXPECTED_ERROR: cannot copy `own` value `a` into non-own parameter `b`
module dpp_own_param_plain_copy_error;

struct Buffer
{
    int value;
}

void copy(Buffer b)
{
}

void bad(own Buffer a)
{
    copy(a);
}