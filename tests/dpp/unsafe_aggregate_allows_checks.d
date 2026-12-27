module dpp_unsafe_aggregate_allows_checks;

struct Buffer
{
    int value;
}

@unsafe class Unchecked
{
    void method()
    {
        own Buffer a;
        own Buffer b = a;
        b = a;
        auto p = new int(1);
    }
}
