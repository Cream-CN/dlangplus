// EXPECTED_ERROR: reason: OnlyInt accepts integer types
module dpp_template_reason_error;

template OnlyInt(T) if (is(T == int))
    @reason("OnlyInt accepts integer types")
    @doc("Instantiate OnlyInt with int")
{
    alias OnlyInt = T;
}

alias Bad = OnlyInt!double;
