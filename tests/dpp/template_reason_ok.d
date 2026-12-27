module dpp_template_reason_ok;

template OnlyInt(T) if (is(T == int))
    @reason("OnlyInt accepts integer types")
    @doc("Instantiate OnlyInt with int")
{
    alias OnlyInt = T;
}

T twice(T)(T x) if (is(T == int))
    @reason("twice only accepts int")
    @doc("twice doubles its integer argument")
{
    return x + x;
}

struct Box(T) if (is(T == int))
    @reason("Box requires an integer payload")
{
    T value;
}

void main()
{
    alias Good = OnlyInt!int;
    Good value = twice(21);
    Box!int box;
    box.value = value;
    assert(box.value == 42);
}
