// Formal regression test for std.realinf.
import std.realinf;
import std.bigint4dpp;
import std.stdio;

@usegc:


void expect(T)(T got, T want, string what) {
    if (got != want) { writeln("FAIL ", what, ": got ", got, " want ", want); assert(0); }
}

void testRealinfBasic() {
    auto a = RealInf.fromLong(3, 128);
    auto b = RealInf.fromLong(7, 128);
    auto c = a + b;
    expect(c.toString().length > 0, true, "str");
    expect((a * b).cmp(RealInf.fromLong(21, 128)) == 0, true, "mul");
    expect((b / a).toDecimalString(10), "2.333333333e+0", "div decimal");
    expect((a - b).cmp(RealInf.fromLong(-4, 128)) == 0, true, "sub");
    expect((-a).cmp(RealInf.fromLong(-3, 128)) == 0, true, "neg");
    auto p = RealInf.fromLong(2, 256); p = p.pow(100);
    expect(p.toDecimalString(15), "1.26765060022823e+30", "pow");
    auto sq = RealInf.fromLong(2, 200).sqrt();
    // sqrt(2) = 1.4142135623730950488016887242096980785696718753769
    string s = sq.toDecimalString(30);
    expect(s, "1.41421356237309504880168872421e+0", "sqrt2 30 digits");
    auto third = RealInf.fromString("0.3333333333333333333333333333333333333333", 256);
    expect(third.toDecimalString(20), "3.3333333333333333333e-1", "parse decimal");
    auto big = RealInf.fromString("1.23456789012345678901234567890123456789e+50", 256);
    expect(big.toDecimalString(30), "1.23456789012345678901234567890e+50", "parse big");
    expect(big.toDouble() > 1e49, true, "toDouble");
    auto d = RealInf.fromDouble(3.5, 256);
    expect(d.cmp(RealInf.fromString("3.5", 256)) == 0, true, "fromDouble");
    expect(RealInf.fromDouble(0.1, 256).toDecimalString(20), "1.0000000000000000555e-1", "double 0.1");
    auto inf = RealInf.infinity();
    auto nan = RealInf.nan();
    expect(inf.isInf(), true, "inf"); expect(nan.isNaN(), true, "nan");
    expect((inf + RealInf.fromLong(1, 256)).isInf(), true, "inf add");
    expect((inf + inf).isInf(), true, "inf+inf");
    expect((inf - inf).isNaN(), true, "inf-inf nan");
    expect((nan + a).isNaN(), true, "nan prop");
    expect((RealInf.fromLong(1, 256) / RealInf.zero(256)).isInf(), true, "div zero inf");
    expect((a / RealInf.zero(128)).isInf(), true, "div zero inf2");
    expect((RealInf.zero(128) / RealInf.zero(128)).isNaN(), true, "0/0 nan");
    // precision effects
    auto piApprox = RealInf.fromString("3.14159265358979323846264338327950288419716939937510", 64);
    expect(piApprox.toDecimalString(20), "3.1415926535897932385e+0", "64-bit pi"); // 64 bits ~ 19.2 digits
    // large exponent and negative
    auto e = RealInf.fromString("-2.5e-5", 128);
    expect(e.toDecimalString(10), "-2.500000000e-5", "negative exp");
    expect((-2 * a).cmp(RealInf.fromLong(-6, 128)) == 0, true, "lh op");
    expect((a + 2L).cmp(RealInf.fromLong(5, 128)) == 0, true, "lh add");
    // abs/neg/setPrecision
    auto z = RealInf.fromLong(-5, 128);
    expect(z.absOp().toDecimalString(3), "5.00e+0", "abs");
    z.setPrecision(32);
    expect(z.prec, 32, "prec set");
    writeln("REALINF_BASIC_OK");
}



void testRealinfAdvanced() {
    auto one = RealInf.fromLong(1, 256);
    auto seven = RealInf.fromLong(7, 256);
    expect((one / seven).toDecimalString(75), "1.42857142857142857142857142857142857142857142857142857142857142857142857143e-1", "1/7 75");
    expect(RealInf.fromLong(2, 256).sqrt().toDecimalString(75), "1.41421356237309504880168872420969807856967187537694807317667973799073247846e+0", "sqrt2 75");
    auto x = RealInf.fromString("1.0001", 256).pow(1000);
    expect(x.toDecimalString(60), "1.10516539260323269724018424010905853746478941966494967340366e+0", "pow");
    // roundtrip
    auto r = RealInf.fromString("1.42857142857142857142857142857142857142857142857142857142857142857142857143e-1", 256);
    expect(r.toDecimalString(75), "1.42857142857142857142857142857142857142857142857142857142857142857142857143e-1", "roundtrip");
    // precision 1024: 1/3 to 150 digits (1024 bits ~ 308 digits)
    auto third = RealInf.fromLong(1, 1024) / RealInf.fromLong(3, 1024);
    string t = third.toDecimalString(150);
    foreach (i; 2 .. 150)
        if (t[i] != '3' && t[i] != '.') { writeln("FAIL 1/3 digit ", i, " ", t[i]); assert(0); }
    expect(t[0 .. 3], "3.3", "1/3 1024 prefix");
    // exponent disparity
    auto big = RealInf.fromString("1e100", 256);
    auto small = RealInf.fromLong(1, 256);
    expect((big + small).toDecimalString(20), "1.0000000000000000000e+100", "exp disparity");
    expect((big - small).toDecimalString(20), "1.0000000000000000000e+100", "exp disparity sub");
    auto z = (big + small) - big;
    // z should be 0 after rounding big+small == big
    if (!z.isZero()) { writeln("FAIL cancellation got ", z); assert(0); }
    // negative cancellation
    auto n = RealInf.fromLong(-5, 256) + RealInf.fromLong(5, 256);
    if (!n.isZero()) { writeln("FAIL neg cancel"); assert(0); }
    // tiny + big
    auto tiny = RealInf.fromString("1e-100", 256);
    expect((small + tiny).toDecimalString(20), "1.0000000000000000000e+0", "tiny lost");
    // precision rounding 2/3 at 8 bits -> 0.10101011b = 0.66796875
    auto p8 = RealInf.fromLong(2, 8) / RealInf.fromLong(3, 8);
    expect(p8.toDecimalString(10), "6.679687500e-1", "8-bit 2/3");
    // direct decimal of known power of two
    auto pow2 = RealInf.fromLong(1, 64) * RealInf.fromLong(2, 64).pow(10);
    expect(pow2.toDecimalString(5), "1.0240e+3", "pow2");
    // special values formatting
    expect(RealInf.infinity(true).toString(), "-inf", "inf str");
    expect(RealInf.nan().toString(), "nan", "nan str");
    // fromDouble roundtrip
    double[] vals = [1.0, -2.5, 0.1, 3.141592653589793, 1e300, 1e-300];
    foreach (v; vals) {
        auto rv = RealInf.fromDouble(v, 256);
        double back = rv.toDouble();
        if (back != v) { writeln("FAIL double roundtrip ", v, " got ", back); assert(0); }
    }
    writeln("REALINF_ADV_OK");
}

void main()
{
    testRealinfBasic();
    testRealinfAdvanced();
    writeln("REALINF_ALL_OK");
}
