// EXPECTED_ERROR: `out` contract condition `false` is always false at compile time
module dpp_contract_const_out_false_error;

int f(int x)
out (r; false)
do
{
    return x;
}
