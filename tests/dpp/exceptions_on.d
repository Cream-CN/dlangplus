// FLAGS: -exceptions=on
module dpp_exceptions_on;

class MyError : Exception
{
    this(string msg) { super(msg); }
}

@usegc void mayThrow()
{
    throw new MyError("boom");
}

@usegc void catches()
{
    try
    {
        mayThrow();
    }
    catch (Exception e)
    {
    }
}