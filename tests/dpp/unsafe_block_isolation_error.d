// EXPECTED_ERROR: use of moved `own` value `c`
module dpp_unsafe_block_isolation_error;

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

    own Buffer c;
    own Buffer d = c;
    d = c;
}
