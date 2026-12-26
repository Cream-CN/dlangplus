module dpp_alloc_builtins;

struct Node
{
    int value;
    Node* next;
    this(int v, Node* n = null)
    {
        value = v;
        next = n;
    }
}

class Box
{
    int value;
    this(int v) { value = v; }
}

struct Pool
{
    Node storage = void;

    Node* emplace(T, Args...)(Args args)
    {
        import core.lifetime : coreEmplace = emplace;
        return coreEmplace!T(&storage, args);
    }
}

struct Bump
{
    ubyte[256] buffer;
    size_t used;

    void[] allocate(size_t n) @trusted
    {
        if (used + n > buffer.length)
            return null;
        auto p = buffer[used .. used + n];
        used += n;
        return p;
    }
}

@usegc void gcAllocation()
{
    auto node = gcNew!Node(1);
    assert(node.value == 1);

    auto box = gcNew!Box(2);
    assert(box.value == 2);
}

void allocatorEmplace()
{
    Pool pool;
    Node* node = allocNew!Node(pool, 3);
    assert(node.value == 3);
}

void allocatorAllocate()
{
    Bump bump;
    Node* node = allocNew!Node(bump, 4);
    assert(node.value == 4);
    assert(bump.used >= Node.sizeof);
}