module dpp_own_param_ok;

struct Buffer
{
    int value;
}

void inspect(borrow Buffer b)
{
}

void ok(own Buffer a)
{
    inspect(a);       // borrows a; must not move it
    own Buffer b = a; // a is still valid here
    inspect(b);
}

borrow int[] view(borrow int[] src)
{
    return src[0..8];
}