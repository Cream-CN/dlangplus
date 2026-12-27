// EXPECTED_ERROR: D++ narrowing conversion: implicit conversion from `double` to `float`
module dpp_narrowing_double_to_float_error;

float narrow(double value)
{
    float result = value;
    return result;
}
