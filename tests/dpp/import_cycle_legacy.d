// FLAGS: -legacy-d
module dpp_import_cycle_legacy;

import dpp_cycle_a;

int useCycle()
{
    return cycleA();
}
