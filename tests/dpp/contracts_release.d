// FLAGS: -contracts=release -release
module dpp_contracts_release;

version (D_PreConditions)
{
}
else
    static assert(false, "-contracts=release must enable precondition compilation under -release");

version (D_PostConditions)
{
}
else
    static assert(false, "-contracts=release must enable postcondition compilation under -release");

int checked(int x)
in (x > 0)
out (r; r >= 0)
do
{
    return x;
}
