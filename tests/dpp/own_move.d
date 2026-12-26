module dpp_own_move;

struct Buffer
{
    int value;
}

own Buffer make()
{
    return Buffer(1);
}

void consume(own Buffer b)
{
}

void inspect(borrow Buffer b)
{
}

void ok()
{
    own Buffer a = make();
    borrow Buffer view = a;
    inspect(view);

    own Buffer b = a; // move a -> b
    consume(b);       // move b into parameter
}