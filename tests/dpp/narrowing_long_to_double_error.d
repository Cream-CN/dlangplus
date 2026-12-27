// EXPECTED_ERROR: D++ narrowing conversion: implicit conversion from `long` to `double`
module dpp_narrowing_long_to_double_error;

double narrow(long value)
{
    double result = value;
    return result;
}
