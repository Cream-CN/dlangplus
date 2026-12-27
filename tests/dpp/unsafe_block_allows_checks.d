module dpp_unsafe_block_allows_checks;

struct Buffer
{
    int value;
}

void mixed()
{
    @unsafe
    {
        own Buffer a;
        own Buffer b = a;
        b = a;
        auto p = new int(1);
    }
}
