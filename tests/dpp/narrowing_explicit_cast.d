module dpp_narrowing_explicit_cast;

float narrow(double value)
{
    float result = cast(float) value;
    return result;
}

long widen(int value)
{
    long result = value;
    return result;
}

double explicitNarrow(long value)
{
    double result = cast(double) value;
    return result;
}
