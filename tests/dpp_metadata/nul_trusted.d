module dpp_nul_trusted;

@trusted("\0abc") void f() {}
