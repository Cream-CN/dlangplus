// EXPECTED_ERROR: cannot pass non-own value `p` to `own` parameter `b`
module dpp_own_param_from_plain_error;

struct Buffer
{
    int value;
}

void consume(own Buffer b)
{
}

void bad()
{
    Buffer p;
    consume(p);
}