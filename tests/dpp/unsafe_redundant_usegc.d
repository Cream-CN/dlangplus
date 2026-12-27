// FLAGS: -warn-redundant-usegc
// EXPECTED_NO_WARNING: is redundant
module dpp_unsafe_redundant_usegc;

@unsafe @usegc void unchecked()
{
}
