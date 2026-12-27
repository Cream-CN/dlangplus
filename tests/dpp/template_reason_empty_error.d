// EXPECTED_ERROR: `@reason` message must not be empty
module dpp_template_reason_empty_error;

template Broken(T) if (is(T == int)) @reason("")
{
    alias Broken = T;
}
