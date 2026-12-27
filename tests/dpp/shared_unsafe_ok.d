module dpp_shared_unsafe_ok;

void main() @safe
{
    shared int x = 0;
    @unsafe
    {
        x = 1;
        int y = x;
        assert(y == 1);
    }
}
