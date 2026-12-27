module std.evil;

@trusted("quote:\" slash:\\ newline:\n tab:\t ctrl:\x01\x1f raw:\xFF\x80\xC3\x28 utf8:中文 😀")
void escapedTrusted()
{
}

T escapedTemplate(T)()
    @reason("reason\n\xFFend")
    @doc("doc\t\"\\中文")
{
    return T.init;
}

struct Box(T) if (is(T == int))
    @reason("box reason \x80")
{
    T value;
}
