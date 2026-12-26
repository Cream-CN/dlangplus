module dpp_pure_safe;

@pure-safe int add(int a, int b)
{
    return a + b;
}

@pure-safe void stackOnly()
{
    int[4] buf;
    buf[0] = 1;
}