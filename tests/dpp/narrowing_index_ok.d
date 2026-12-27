module dpp_narrowing_index_ok;

int pick()
{
    int[4] values = [1, 2, 3, 4];
    int i = 1;
    values[i] = values[i + 1];
    int[] slice = values[1 .. 3];
    return slice[0];
}
