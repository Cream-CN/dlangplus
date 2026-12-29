module const_impure_error;

int g;

@_Dlangplus_Const_
int f(int x) {
    g = x;
    return x;
}
