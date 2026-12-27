// FLAGS: -check-trusted
module dpp_trusted_check_ok;

@trusted("propagates the caller invariant") int read(int* p)
{
    return *p;
}

void postfix() @trusted("checked bounds above")
{
}
