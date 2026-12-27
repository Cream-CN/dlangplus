module dpp_shared_sync_ok;

void main() @safe
{
    shared int x = 0;
    synchronized
    {
        x = 1;
        int y = x;
        assert(y == 1);
    }
}
