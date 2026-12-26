// EXPECTED_ERROR: use of moved `own` value `a`
module dpp_own_move_use_after_error;

struct Buffer
{
    int value;
}

void bad()
{
    own Buffer a;
    own Buffer b = a;
    int x = a.value;
}