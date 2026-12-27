module dpp_unsafe_unit_declaration;

@unsafe;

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
