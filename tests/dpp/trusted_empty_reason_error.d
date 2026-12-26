// EXPECTED_ERROR: `@trusted` reason must not be empty
module dpp_trusted_empty_reason_error;

@trusted("") void invalid()
{
}