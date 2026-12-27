// EXPECTED_ERROR: cannot read shared variable `x` in `@safe` code
module dpp_shared_read_error;

shared int x;

int readIt() @safe
{
    return x;
}
