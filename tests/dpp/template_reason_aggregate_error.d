// EXPECTED_ERROR: reason: Box requires an integer payload
module dpp_template_reason_aggregate_error;

struct Box(T) if (is(T == int))
    @reason("Box requires an integer payload")
{
    T value;
}

Box!double bad;
