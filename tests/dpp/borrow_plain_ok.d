module dpp_borrow_plain_ok;

struct Buffer
{
    int value;
}

borrow Buffer identity(borrow Buffer b)
{
    return b;
}

void take(borrow Buffer b)
{
}

void main()
{
    Buffer local;
    borrow Buffer a = local;
    borrow Buffer b = a;
    b = a;
    take(a);
    borrow Buffer c = identity(b);
}
