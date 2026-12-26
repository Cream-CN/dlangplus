module dpp_gc_policy_allowed;

@usegc void functionAllowsGC()
{
    auto p = new int(1);
    int[] a = new int[4];
    a ~= 1;
}

void statementBlockAllowsGC()
{
    @usegc(region)
    {
        auto p = new int(2);
        int[] a = new int[8];
        a ~= 3;
    }
}

void stackOnly()
{
    int[4] buffer;
    buffer[0] = 1;
}
@usegc void allocates()
{
    auto p = new int(3);
}

@usegc void functionCallToUseGC()
{
    allocates();
}

void blockCallToUseGC()
{
    @usegc
    {
        allocates();
    }
}
