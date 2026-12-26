// EXPECTED_ERROR: use of moved `own` value `a`
module dpp_own_assign_move_error;

struct Buffer
{
    int value;
}

void bad()
{
    own Buffer a;
    own Buffer b;
    b = a;
    int x = a.value;
}