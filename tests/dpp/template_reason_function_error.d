// EXPECTED_ERROR: reason: twice only accepts int
module dpp_template_reason_function_error;

T twice(T)(T x) if (is(T == int))
    @reason("twice only accepts int")
{
    return x + x;
}

void bad()
{
    twice(1.5);
}
