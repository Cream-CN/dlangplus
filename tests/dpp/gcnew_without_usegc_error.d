// EXPECTED_ERROR: requires an `@usegc` context
module dpp_gcnew_without_usegc_error;

struct Node
{
    int value;
    this(int v) { value = v; }
}

void implicitGC()
{
    auto node = gcNew!Node(1);
}