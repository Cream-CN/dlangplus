module dpp_contract_const_ok;

int f(int x)
in (x > 0)
out (r; r >= x)
do
{
    return x;
}

int g(int x)
in (x == 0 || x > 0)
out (r; r <= 1)
do
{
    return x == 0 ? 0 : 1;
}
