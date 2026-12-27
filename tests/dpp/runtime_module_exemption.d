import std.dpp_runtime_fixture;

void main()
{
    int a = runtimeAlloc();
    int b = runtimeNarrow(3);
    auto arr = duplicate(4);
    assert(a == 8 && b + arr.length == 4);
}
