// FLAGS: -Wnarrowing
// EXPECTED_WARNING: D++ narrowing conversion from `double` to `float`
module dpp_narrowing_warning;

float narrow(double value)
{
    float result = value;
    return result;
}
