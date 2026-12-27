module dpp_nul_template;

T f(T)()
    @reason("abc\0def")
{
    return T.init;
}
