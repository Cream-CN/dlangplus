// FLAGS: -exceptions=off
// EXPECTED_ERROR: cannot use try-catch statements
module dpp_exceptions_off_try_error;

void f()
{
    try
    {
    }
    catch (Exception e)
    {
    }
}