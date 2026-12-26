// EXPECTED_ERROR: cannot move a view or field of `own` value `a`
module dpp_own_view_move_error;

void bad()
{
    own int[] a;
    own int[] slice = a[0..2];
}