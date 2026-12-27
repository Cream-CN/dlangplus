// FLAGS: -check-trusted
// EXPECTED_ERROR: `@trusted` requires a non-empty invariant reason with `-check-trusted`
module dpp_trusted_check_missing_error;

@trusted void unsafeWrapper()
{
}
