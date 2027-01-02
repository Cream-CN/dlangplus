// FLAGS: -legacy-d -contracts=release -release
module dpp_contract_const_legacy_ok;

int f(int x)
in (false)
out (r; false)
do
{
    return x;
}
