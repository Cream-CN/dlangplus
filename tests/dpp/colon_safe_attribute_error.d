// EXPECTED_ERROR: is not allowed in a `@safe` function
module dpp_colon_safe_attribute_error;

@safe:

void unsafeCast()
{
    int* p = cast(int*)0x1234;
    *p = 1;
}
