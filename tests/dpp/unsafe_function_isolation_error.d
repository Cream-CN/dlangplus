// EXPECTED_ERROR: use of moved `own` value `a`
module dpp_unsafe_function_isolation_error;

struct Buffer
{
    int value;
}

@unsafe void unchecked()
{
    own Buffer a;
    own Buffer b = a;
    b = a;
}

void checked()
{
    own Buffer a;
    own Buffer b = a;
    b = a;
}
