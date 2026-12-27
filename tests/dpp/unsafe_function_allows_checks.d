module dpp_unsafe_function_allows_checks;

struct Buffer
{
    int value;
}

@unsafe void unchecked()
{
    own Buffer a;
    own Buffer b = a;
    b = a;
    Buffer copy = a;
    auto p = new int(1);
}
