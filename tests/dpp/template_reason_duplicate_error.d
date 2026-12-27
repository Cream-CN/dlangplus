// EXPECTED_ERROR: duplicate `@reason` template annotation
module dpp_template_reason_duplicate_error;

template Broken(T) if (is(T == int)) @reason("first") @reason("second")
{
    alias Broken = T;
}
