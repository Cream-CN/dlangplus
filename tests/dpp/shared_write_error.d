// EXPECTED_ERROR: cannot assign to shared variable `x` in `@safe` code
module dpp_shared_write_error;

void writeIt() @safe
{
    shared int x = 0;
    x = 1;
}
