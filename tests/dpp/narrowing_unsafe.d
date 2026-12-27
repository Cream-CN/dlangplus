module dpp_narrowing_unsafe;

@unsafe float narrowAtFunction(double value)
{
    float result = value;
    return result;
}

float narrowInBlock(double value)
{
    @unsafe
    {
        float result = value;
        return result;
    }
}
