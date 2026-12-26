// EXPECTED_ERROR: use of moved `own` value `a`
module dpp_own_with_usegc_error;

struct Buffer
{
    int value;
}

@usegc void bad()
{
    own Buffer a;
    own Buffer b = a;
    int x = a.value;
}