module dpp_nul_template_doc;

T f(T)()
    @doc("\0abc")
{
    return T.init;
}
