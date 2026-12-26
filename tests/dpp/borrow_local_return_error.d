// EXPECTED_ERROR: cannot return `borrow` of local variable `view`
module dpp_borrow_local_return_error;

struct Buffer
{
    int value;
}

borrow Buffer bad()
{
    Buffer local;
    borrow Buffer view = local;
    return view;
}