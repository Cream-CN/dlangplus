// EXPECTED_ERROR: D++ cyclic import detected: dpp_cycle_a -> dpp_cycle_b -> dpp_cycle_a
module dpp_import_cycle_error;

import dpp_cycle_a;

int useCycle()
{
    return cycleA();
}
