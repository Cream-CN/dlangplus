module dpp_unsafe_global_attribute;

@unsafe:

struct Buffer
{
    int value;
}

void unchecked()
{
    own Buffer a;
    own Buffer b = a;
    b = a;
    auto p = new int(1);
}
