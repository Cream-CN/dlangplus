// EXPECTED_ERROR: cannot pass `borrow` value `view` to non-own parameter `b`
module dpp_borrow_to_plain_param_error;

struct Buffer
{
    int value;
}

void take(Buffer b)
{
}

void bad()
{
    Buffer local;
    borrow Buffer view = local;
    take(view);
}
