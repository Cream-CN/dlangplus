module dpp_trusted_reason;

@trusted("validated by audit #42") void prefixForm()
{
}

void postfixForm() @trusted("checked caller invariants")
{
}