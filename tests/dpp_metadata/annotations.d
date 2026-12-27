module dpp_metadata_fixture;

@trusted("keeps bounds invariant: index < data.length")
int checkedIndex(const int[] data, size_t i)
{
    return data.ptr[i];
}

T zero(T)()
    @reason("computes the zero value for element type T")
    @doc("Returns T.init without calling any constructors.")
{
    return T.init;
}

T twice(T)(T x) if (is(T == int))
    @reason("twice only accepts int")
    @doc("twice doubles its integer argument")
{
    return x + x;
}

struct Box(T) if (is(T == int))
    @reason("Box requires an integer payload")
    @doc("Box wraps a single T value.")
{
    T value;
}

@usegc void main()
{
    assert(checkedIndex([1, 2, 3], 1) == 2);
    assert(zero!int == 0);
    assert(twice(21) == 42);
    Box!int box;
    box.value = 7;
    assert(box.value == 7);
}
