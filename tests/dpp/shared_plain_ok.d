module dpp_shared_plain_ok;

void main()
{
    shared int x = 0;
    x = 1;
    int y = x;
    assert(y == 1);
}
