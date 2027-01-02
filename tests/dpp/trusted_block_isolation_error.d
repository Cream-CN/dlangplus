// EXPECTED_ERROR: cannot call `@system` function `core.stdc.stdlib.malloc`
module dpp_trusted_block_isolation_error;

import core.stdc.stdlib : malloc;

@safe void f()
{
    @trusted
    {
        auto p = malloc(4);
    }

    auto q = malloc(4);
}
