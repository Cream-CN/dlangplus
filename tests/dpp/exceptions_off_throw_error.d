// FLAGS: -exceptions=off
// EXPECTED_ERROR: cannot use `throw` statements
module dpp_exceptions_off_throw_error;

class MyError : Exception
{
    this(string msg) { super(msg); }
}

void f()
{
    throw new MyError("boom");
}