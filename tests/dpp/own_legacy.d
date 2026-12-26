// FLAGS: -legacy-d
module dpp_own_legacy;

struct Buffer
{
    int value;
}

void legacyAllowsCopy()
{
    own Buffer a;
    Buffer copy = a;
}