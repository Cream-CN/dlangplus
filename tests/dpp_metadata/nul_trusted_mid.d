module dpp_nul_trusted_mid;

@trusted("abc\0def") void f() {}
