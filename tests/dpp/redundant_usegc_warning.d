// FLAGS: -warn-redundant-usegc
// EXPECTED_WARNING: `@usegc` on function `dpp_redundant_usegc_warning.idle` is redundant
module dpp_redundant_usegc_warning;

@usegc void idle()
{
}
