// Formal regression test for std.realinf.
import std.realinf;
import std.bigint4dpp;
import std.stdio;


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



