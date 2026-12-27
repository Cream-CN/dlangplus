// EXPECTED_ERROR: doc: Instantiate OnlyInt with int
module dpp_template_doc_error;

template OnlyInt(T) if (is(T == int))
    @reason("OnlyInt accepts integer types")
    @doc("Instantiate OnlyInt with int")
{
    alias OnlyInt = T;
}

alias Bad = OnlyInt!double;
