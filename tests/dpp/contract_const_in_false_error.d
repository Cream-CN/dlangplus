// EXPECTED_ERROR: `in` contract condition `false` is always false at compile time
module dpp_contract_const_in_false_error;

int f(int x)
in (false)
do
{
    return x;
}
