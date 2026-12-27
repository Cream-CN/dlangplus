// FLAGS: -legacy-d
module dpp_narrowing_legacy;

float narrow(double value)
{
    float result = value;
    return result;
}
