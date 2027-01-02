// FLAGS: -contracts=release -release
// EXPECTED_ERROR: `in` contract condition is always false at compile time
module dpp_contract_const_release_error;

int f(int x)
in (false)
out (r; false)
do
{
    return x;
}
