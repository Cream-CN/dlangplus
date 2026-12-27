module dpp_shared_atomic_method_ok;

struct Counter
{
    int value;
    @safe int load() shared
    {
        return 0;
    }
    @safe void store(int v) shared
    {
    }
}

shared Counter counter;

void main() @safe
{
    int v = counter.load();
    counter.store(v + 1);
    assert(v == 0);
}
