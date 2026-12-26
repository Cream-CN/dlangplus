module dpp_own_return_ok;

struct Buffer
{
    int value;
}

own Buffer makeOwn()
{
    own Buffer b;
    return b; // moves b out
}

own Buffer makePlain()
{
    Buffer b;
    return b; // a fresh value promoted to owned by the return type
}

borrow int[] view(borrow int[] src)
{
    return src[0..8]; // borrows from a borrow parameter
}