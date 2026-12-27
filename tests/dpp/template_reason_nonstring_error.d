// EXPECTED_ERROR: `@reason` requires a string literal argument
module dpp_template_reason_nonstring_error;

template Broken(T) if (is(T == int)) @reason(42)
{
    alias Broken = T;
}
