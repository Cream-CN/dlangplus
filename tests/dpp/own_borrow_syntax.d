module dpp_own_borrow_syntax;

struct Buffer
{
    int value;
}

own Buffer makeBuf()
{
    Buffer b;
    return b;
}

void consume(own Buffer b)
{
}

void inspect(borrow Buffer b)
{
}

void demo()
{
    own Buffer a;
    borrow Buffer view = a;
    own int count;
    borrow const(char)[] text;
    consume(a);
    inspect(view);
}