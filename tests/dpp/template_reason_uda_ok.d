module dpp_template_reason_uda_ok;

struct reason
{
    string text;
}

struct doc
{
    string text;
}

@reason("prefix UDA") void prefixForm()
{
}

void postfixReason() @reason("postfix UDA")
{
}

void postfixDoc() @doc("postfix doc UDA")
{
}
