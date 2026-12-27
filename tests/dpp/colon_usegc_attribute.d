module dpp_colon_usegc_attribute;

@usegc:

int[] make()
{
    auto p = new int(3);
    int[] values = [1, 2, 3];
    values[0] = *p;
    return values;
}
