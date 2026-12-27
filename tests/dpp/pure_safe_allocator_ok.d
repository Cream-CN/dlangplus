module dpp_pure_safe_allocator_ok;

struct Buf
{
    int[4] data;
}

@pure-safe void stackOnly()
{
    Buf b;
    b.data[0] = 41;
    assert(b.data[0] + 1 == 42);
}
