// EXPECTED_ERROR: conflicting ownership qualifiers `own` and `borrow`
module dpp_own_borrow_conflict_error;

struct Buffer
{
    int value;
}

void f()
{
    own borrow Buffer b;
}