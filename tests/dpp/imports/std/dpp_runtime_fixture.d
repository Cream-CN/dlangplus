module std.dpp_runtime_fixture;

class Box
{
    int* p;
    this() { p = new int(7); }
}

T[] duplicate(T)(T value)
{
    T[] result;
    result ~= value;
    return result;
}

int runtimeAlloc()
{
    auto box = new Box();
    auto arr = duplicate(3);
    return *box.p + arr.length;
}

int runtimeNarrow(long value)
{
    return value;
}
