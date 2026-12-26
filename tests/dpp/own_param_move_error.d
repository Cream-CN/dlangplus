// EXPECTED_ERROR: use of moved `own` value `a`
module dpp_own_param_move_error;

struct Buffer
{
    int value;
}

void consume(own Buffer b)
{
}

void inspect(borrow Buffer b)
{
}

void bad(own Buffer a)
{
    consume(a);
    inspect(a);
}