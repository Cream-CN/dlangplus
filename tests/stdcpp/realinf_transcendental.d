// Regression test for elementary transcendental functions in std.realinf.
// Uses core.stdc.stdio to avoid pulling std.stdio/std.format into this test.
import std.realinf;
import core.stdc.stdio : printf;
import core.stdc.stdlib : exit;

void checkDecimal(RealInf got, string want, string what, size_t digits = 30)
{
    string s = got.toDecimalString(digits);
    if (s != want)
    {
        printf("FAIL %.*s: got %.*s want %.*s\n",
            cast(int) what.length, what.ptr,
            cast(int) s.length, s.ptr,
            cast(int) want.length, want.ptr);
        exit(1);
    }
}

void checkTrue(bool cond, string what)
{
    if (!cond)
    {
        printf("FAIL %.*s\n", cast(int) what.length, what.ptr);
        exit(1);
    }
}

void main()
{
    // Constants and basic exp/ln.
    checkDecimal(RealInf.pi(256), "3.14159265358979323846264338328e+0", "pi");
    checkDecimal(RealInf.e(256), "2.71828182845904523536028747135e+0", "e");
    auto one = RealInf.fromLong(1, 256);
    checkDecimal(one.exp(), "2.71828182845904523536028747135e+0", "exp(1) via UFCS");
    checkDecimal(exp(one), "2.71828182845904523536028747135e+0", "exp(1) free function");
    auto two = RealInf.fromLong(2, 256);
    checkDecimal(two.ln(), "6.93147180559945309417232121458e-1", "ln(2)");
    checkDecimal(RealInf.fromLong(10, 256).ln(), "2.30258509299404568401799145468e+0", "ln(10)");
    checkDecimal(two.log(), "6.93147180559945309417232121458e-1", "log(2)");
    checkDecimal(two.log2(), "1.00000000000000000000000000000e+0", "log2(2)");
    checkDecimal(RealInf.fromLong(1000, 256).log10(), "3.00000000000000000000000000000e+0", "log10(1000)");
    checkDecimal(RealInf.fromLong(8, 256).log2(), "3.00000000000000000000000000000e+0", "log2(8)");
    checkDecimal(two.ln().exp(), "2.00000000000000000000000000000e+0", "exp(ln(2))");

    // Trigonometry against exact special values.
    auto pi = RealInf.pi(256);
    checkDecimal((pi / 6).sin(), "5.00000000000000000000000000000e-1", "sin(pi/6)");
    checkDecimal((pi / 3).cos(), "5.00000000000000000000000000000e-1", "cos(pi/3)");
    checkDecimal((pi / 2).sin(), "1.00000000000000000000000000000e+0", "sin(pi/2)");
    checkDecimal(pi.cos(), "-1.00000000000000000000000000000e+0", "cos(pi)");
    checkDecimal((pi / 4).tan(), "1.00000000000000000000000000000e+0", "tan(pi/4)");
    checkDecimal((pi / 6).negated().sin(), "-5.00000000000000000000000000000e-1", "sin(-pi/6)");
    checkDecimal(two.sin(), "9.09297426825681695396019865912e-1", "sin(2)");
    checkDecimal(two.cos(), "-4.16146836547142386997568229501e-1", "cos(2)");
    checkDecimal((pi / 7).sin(), "4.33883739117558120475768332848e-1", "sin(pi/7)");

    // Inverse trigonometric functions.
    checkDecimal(one.atan(), "7.85398163397448309615660845820e-1", "atan(1)");
    checkDecimal(two.atan(), "1.10714871779409050301706546018e+0", "atan(2)");
    auto half = RealInf.fromString("0.5", 256);
    checkDecimal(half.asin(), "5.23598775598298873077107230547e-1", "asin(1/2)");
    checkDecimal(half.acos(), "1.04719755119659774615421446109e+0", "acos(1/2)");
    checkDecimal(one.acos(), "0", "acos(1)");
    checkDecimal(one.negated().acos(), "3.14159265358979323846264338328e+0", "acos(-1)");

    // Hyperbolic functions.
    checkDecimal(one.sinh(), "1.17520119364380145688238185060e+0", "sinh(1)");
    checkDecimal(one.cosh(), "1.54308063481524377847790562076e+0", "cosh(1)");
    checkDecimal(one.tanh(), "7.61594155955764888119458282605e-1", "tanh(1)");

    // Real powers.
    checkDecimal(two.sqrt(), "1.41421356237309504880168872421e+0", "sqrt(2)");
    checkDecimal(two.pow(RealInf.fromString("0.5", 256)), "1.41421356237309504880168872421e+0", "pow(2, 0.5)");
    checkDecimal(two.pow(RealInf.fromString("1.5", 256)), "2.82842712474619009760337744842e+0", "pow(2, 1.5)");
    checkDecimal(RealInf.fromLong(3, 256).pow(RealInf.fromString("2.5", 256)), "1.55884572681198956417470170736e+1", "pow(3, 2.5)");
    checkDecimal(two.pow(RealInf.fromLong(-100, 256)), "7.88860905221011805411728565283e-31", "pow(2, -100)");
    checkDecimal(RealInf.fromLong(1, 256).pow(RealInf.fromString("1e30", 256)), "1.00000000000000000000000000000e+0", "pow(1, huge)");
    checkDecimal(RealInf.fromLong(-1000, 256).exp(), "5.07595889754945676529180947957e-435", "exp(-1000)");
    checkDecimal(RealInf.fromLong(-2, 256).pow(RealInf.fromLong(3, 256)), "-8.00000000000000000000000000000e+0", "pow(-2, 3)");
    checkTrue(RealInf.fromLong(-2, 256).pow(half).isNaN(), "pow(-2, 0.5) is NaN");

    checkDecimal(RealInf.fromLong(-2, 256).pow(RealInf.fromLong(4, 256)), "1.60000000000000000000000000000e+1", "pow(-2, 4)");
    checkDecimal(RealInf.fromLong(-2, 256).pow(RealInf.fromLong(-1, 256)), "-5.00000000000000000000000000000e-1", "pow(-2, -1)");
    checkTrue(RealInf.infinity(true).pow(RealInf.fromLong(3, 256)).isInf() && RealInf.infinity(true).pow(RealInf.fromLong(3, 256)).isNegative(), "pow(-inf, 3) = -inf");
    checkTrue(RealInf.infinity(true).pow(RealInf.fromLong(2, 256)).isInf() && !RealInf.infinity(true).pow(RealInf.fromLong(2, 256)).isNegative(), "pow(-inf, 2) = +inf");

    // Special values and domains.
    checkTrue(RealInf.fromLong(0, 256).ln().isInf() && RealInf.fromLong(0, 256).ln().isNegative(), "ln(0) = -inf");
    checkTrue(RealInf.fromLong(-1, 256).ln().isNaN(), "ln(-1) = NaN");
    checkTrue(RealInf.infinity(true).exp().isZero(), "exp(-inf) = 0");
    checkTrue(RealInf.infinity(false).exp().isInf(), "exp(+inf) = +inf");
    checkTrue(RealInf.fromLong(2, 256).asin().isNaN(), "asin(2) = NaN");
    checkTrue(RealInf.fromLong(2, 256).acos().isNaN(), "acos(2) = NaN");
    checkTrue(RealInf.infinity().sin().isNaN(), "sin(inf) = NaN");

    printf("REALINF_TRANSCENDENTAL_ALL_OK\n");
}
