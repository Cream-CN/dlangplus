// FLAGS: -warn-redundant-usegc
// EXPECTED_NO_WARNING: is redundant
module dpp_redundant_usegc_active;

@usegc void active()
{
    auto p = new int;
}

@usegc void caller()
{
    active();
}