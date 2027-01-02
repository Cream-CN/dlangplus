module dpp_trusted_block_safe_ok;

import core.stdc.stdlib : free, malloc;

@safe int blocked()
{
    @trusted
    {
        auto p = cast(int*) malloc(4);
        free(p);
    }

    @trusted("audited manual memory use")
    {
        auto q = cast(int*) malloc(8);
        free(q);
    }

    return 1;
}
