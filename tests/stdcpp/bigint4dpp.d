// Formal regression test for std.bigint4dpp / std.bigintx.
import std.bigint4dpp;
import std.bigintx;
import std.stdio;


void expect(T)(T got, T want, string what) {
    if (got != want) { writeln("FAIL ", what, ": got ", got, " want ", want); assert(0); }
}

void testBigint4dpp() {
    // constructors and strings
    auto z = Bigint4dpp.zero();
    expect(z.toString(), "0", "zero str");
    expect(Bigint4dpp(0).toString(), "0", "zero");
    expect(Bigint4dpp(-12345).toString(), "-12345", "neg ctor");
    expect(Bigint4dpp("-123456789012345678901234567890").toString(), "-123456789012345678901234567890", "str");
    expect(Bigint4dpp("0xdeadbeef", 0).toString(), "3735928559", "hex base0");
    expect(Bigint4dpp("ff", 16).toString(16), "ff", "hex str");
    expect(Bigint4dpp("101", 2).toString(), "5", "bin");
    auto p = Bigint4dpp.fromString("123456789012345678901234567890");
    expect(p.toString(16), "18ee90ff6c373e0ee4e3f0ad2", "hex out");

    // parsing and signs/trunc/floor/ceil
    auto a = Bigint4dpp(-7);
    auto b = Bigint4dpp(3);
    Bigint4dpp q, r;
    a.tdivQR(b, q, r);
    expect(q.toString(), "-2", "tdiv q"); expect(r.toString(), "-1", "tdiv r");
    a.fdivQR(b, q, r);
    expect(q.toString(), "-3", "fdiv q"); expect(r.toString(), "2", "fdiv r");
    a.cdivQR(b, q, r);
    expect(q.toString(), "-2", "cdiv q"); expect(r.toString(), "-1", "cdiv r");
    auto c = Bigint4dpp(7), d = Bigint4dpp(-3);
    c.fdivQR(d, q, r); expect(q.toString(), "-3", "fdiv q2"); expect(r.toString(), "-2", "fdiv r2");
    c.cdivQR(d, q, r); expect(q.toString(), "-2", "cdiv q2"); expect(r.toString(), "1", "cdiv r2");

    // operators
    auto x = Bigint4dpp(10), y = Bigint4dpp(3);
    expect((x + y).toString(), "13", "add op");
    expect((x - y).toString(), "7", "sub op");
    expect((x * y).toString(), "30", "mul op");
    expect((x / y).toString(), "3", "div op");
    expect((x % y).toString(), "1", "mod op");
    expect((-x).toString(), "-10", "unary");
    expect((Bigint4dpp(2) ^^ Bigint4dpp(100)).toString(), "1267650600228229401496703205376", "pow");
    expect((Bigint4dpp(1) << 100).toString(), "1267650600228229401496703205376", "shl");
    expect((Bigint4dpp(-9) >> 1).toString(), "-5", "sar");
    expect((Bigint4dpp(9) >> 1).toString(), "4", "shr");
    x += y; expect(x.toString(), "13", "addassign");
    x -= 3; expect(x.toString(), "10", "subassign int");
    x *= 2; expect(x.toString(), "20", "mulassign");
    x /= 3; expect(x.toString(), "6", "divassign");
    expect((5 + Bigint4dpp(7)).toString(), "12", "radd");

    // bitwise
    auto m = Bigint4dpp(0xF0), n = Bigint4dpp(0x3C);
    expect((m & n).toString(), "48", "and");
    expect((m | n).toString(), "252", "ior");
    expect((m ^ n).toString(), "204", "xor");
    expect((~Bigint4dpp(0)).toString(), "-1", "com0");
    expect((~Bigint4dpp(5)).toString(), "-6", "com5");
    auto neg = Bigint4dpp(-1);
    expect((neg & Bigint4dpp(0xFF)).toString(), "255", "neg and");
    expect(neg.popcount(), size_t.max, "popcount neg");
    auto bits = Bigint4dpp(0);
    bits.setBit(100); expect(bits.testBit(100), true, "setbit");
    expect(bits.bitLength(), 101, "bitlen");
    bits.clrBit(100); expect(bits.isZero(), true, "clrbit");
    bits.combit(5); expect(bits.toString(), "32", "combit");

    // number theory
    auto g = Bigint4dpp.gcdOf(Bigint4dpp(1071), Bigint4dpp(462));
    expect(g.toString(), "21", "gcd");
    expect(Bigint4dpp.lcmOf(Bigint4dpp(4), Bigint4dpp(6)).toString(), "12", "lcm");
    Bigint4dpp inv; expect(Bigint4dpp.inverse(Bigint4dpp(3), Bigint4dpp(11), inv), true, "inv ok");
    expect(inv.toString(), "4", "inv val");
    expect(Bigint4dpp.inverse(Bigint4dpp(4), Bigint4dpp(8), inv), false, "inv fail");
    auto pw = Bigint4dpp(2); auto pe = Bigint4dpp(10), pm = Bigint4dpp(1000); pw.powm(pe, pm);
    expect(pw.toString(), "24", "powm");
    auto sqrtArg = Bigint4dpp(123456789); auto sw = sqrtArg.sqrt();
    expect(sw.toString(), "11111", "sqrt");
    Bigint4dpp srq, srr; sqrtArg.sqrtRem(srq, srr);
    expect(srq.toString(), "11111", "sqrtrem q"); expect(srr.toString(), "2468", "sqrtrem r");

    // conversions
    auto big = Bigint4dpp("18446744073709551615");
    expect(big.fitsUlong(), true, "fits ulong"); expect(big.toUlong(), ulong.max, "get ulong");
    expect((big + 1).fitsUlong(), false, "no fits ulong");
    auto minl = Bigint4dpp(long.min);
    expect(minl.fitsLong(), true, "fits long min");
    expect(minl.toLong(), long.min, "get long min");
    expect(Bigint4dpp(255).fitsUint(), true, "fits uint");
    expect(Bigint4dpp(2147483648L).fitsInt(), false, "fits int false");

    // GMP style
    mpz_t g1, g2, g3;
    mpz_init(g1); mpz_init(g2); mpz_init(g3);
    mpz_set_str(g1, "12345678901234567890");
    mpz_set_ui(g2, 99);
    mpz_add(g3, g1, g2);
    expect(g3.toString(), "12345678901234567989", "mpz add");
    mpz_mul(g3, g1, g2);
    expect(g3.toString(), "1222222211222222221110", "mpz mul");
    mpz_sub_ui(g3, g1, 1);
    expect(g3.toString(), "12345678901234567889", "mpz sub_ui");
    mpz_neg(g3, g1);
    expect(g3.toString(), "-12345678901234567890", "mpz neg");
    mpz_abs(g3, g3);
    expect(g3.toString(), "12345678901234567890", "mpz abs");
    mpz_mul_2exp(g3, g1, 8);
    expect((g3 / Bigint4dpp(256)).toString(), g1.toString(), "mpz mul2exp");
    auto m9 = Bigint4dpp(-9);
    mpz_tdiv_q_2exp(g3, m9, 1);
    expect(g3.toString(), "-4", "mpz tdiv2exp");
    mpz_fdiv_q_2exp(g3, m9, 1);
    expect(g3.toString(), "-5", "mpz fdiv2exp");
    mpz_set_si(g3, -42L); expect(mpz_get_si(g3), -42, "set/get si");
    expect(mpz_sgn(g3), -1, "sgn");
    auto five = Bigint4dpp(5), minus1 = Bigint4dpp(-1), fff = Bigint4dpp(255), v21 = Bigint4dpp(21), v6 = Bigint4dpp(6);
    mpz_com(g3, five); expect(g3.toString(), "-6", "mpz com");
    mpz_and(g3, minus1, fff); expect(g3.toString(), "255", "mpz and");
    mpz_lcm(g3, v21, v6); expect(g3.toString(), "42", "mpz lcm");
    mpz_ui_pow_ui(g3, 3, 20); expect(g3.toString(), "3486784401", "mpz ui_pow");
    auto pc = Bigint4dpp(0xF0F);
    expect(mpz_popcount(pc), 8, "mpz popcount");
    auto v255 = Bigint4dpp(255);
    expect(mpz_sizeinbase(v255, 16), 2, "mpz sizeinbase");
}



void testBigintX() {
    alias U8 = BigintX!8;
    alias S8 = BigintX!(8, true);
    auto u = U8(250);
    expect(u.toString(), "250", "u8 str");
    expect((u + U8(10)).toString(), "4", "u8 wrap add");
    expect((U8(0) - U8(1)).toString(), "255", "u8 wrap sub");
    expect((-U8(1)).toString(), "255", "u8 neg");
    expect((U8(200) * U8(2)).toString(), "144", "u8 wrap mul");
    expect((~U8(5)).toString(), "250", "u8 not");
    expect((U8(5) & U8(3)).toString(), "1", "u8 and");
    expect((U8(5) | U8(3)).toString(), "7", "u8 or");
    expect((U8(5) ^ U8(3)).toString(), "6", "u8 xor");
    expect((U8(1) << 7).toString(), "128", "u8 shl");
    expect((U8(1) << 8).toString(), "0", "u8 shl overflow");
    expect((U8(255) >> 4).toString(), "15", "u8 shr");
    expect(U8(200) > U8(100), true, "u8 cmp");
    expect(U8.maxValue().toString(), "255", "u8 max");
    expect(U8.minValue().toString(), "0", "u8 min");

    auto s = S8(-1);
    expect(s.toString(), "-1", "s8 -1");
    expect(S8(127).toString(), "127", "s8 max");
    expect(S8.minValue().toString(), "-128", "s8 min");
    expect(S8.maxValue().toString(), "127", "s8 maxval");
    expect((S8(100) + S8(30)).toString(), "-126", "s8 wrap add");
    expect((S8(-128) - S8(1)).toString(), "127", "s8 wrap sub");
    expect((S8(-7) / S8(3)).toString(), "-2", "s8 div");
    expect((S8(-7) % S8(3)).toString(), "-1", "s8 mod");
    expect((S8(-8) >> 1).toString(), "-4", "s8 sar");
    expect((S8(-7) >> 1).toString(), "-4", "s8 sar neg");
    expect((S8(-1) >> 10).toString(), "-1", "s8 sar full");
    expect((S8(1) << 7).toString(), "-128", "s8 shl sign");
    expect(S8(-1) < S8(0), true, "s8 cmp");
    auto s200 = S8(200);
    expect(s200.toString(), "-56", "s8 wrap ctor");
    expect(s200.toBigint4dpp().toString(), "-56", "s8 bigint");
    expect(s200.toUnsignedBigint().toString(), "200", "s8 raw");
    expect(S8.fromString("-128").toString(), "-128", "s8 parse");
    expect(U8.fromString("255").toString(), "255", "u8 parse");

    // 1-bit and 65536-bit boundary types
    alias U1 = BigintX!1;
    expect((U1(1) + U1(1)).toString(), "0", "u1 add wrap");
    expect(U1.maxValue().toString(), "1", "u1 max");
    alias U16K = BigintX!65536;
    alias S16K = BigintX!(65536, true);
    auto big = U16K(1);
    big = big << 65535;
    expect(big.toString(16).length, 16384, "64k hex digits"); // 2^65535 hex = 1 followed by 16383 zeros => length 16384
    expect(big.bitLength(), 65536, "64k bitlen");
    expect((big + big).toString(), "0", "64k wrap add");
    expect(S16K(-1).toString(), "-1", "64k signed -1");
    expect(U16K.maxValue().bitLength(), 65536, "64k max bitlen");

    // assignment ops and comparisons
    u = U8(100); u += 100; expect(u.toString(), "200", "u8 addassign");
    u *= 2; expect(u.toString(), "144", "u8 mulassign");
    expect(U8(5) == U8(5), true, "u8 eq");
    expect(U8(5) != U8(6), true, "u8 neq");
    expect(U8(3) < 4, true, "u8 cmp int");
    // cross type hash
    expect(U8(3).toHash() == U8(3).toHash(), true, "hash");
    writeln("BIGX_ALL_OK");
}


void testDivisionFuzz()
{
    ulong seed = 88172645463325252UL;
    ulong rnd() { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return seed; }
    foreach (iter; 0 .. 200)
    {
        Bigint4dpp a = Bigint4dpp.fromUlong(rnd() >> (rnd() % 40));
        Bigint4dpp b = Bigint4dpp.fromUlong(rnd() >> (rnd() % 40));
        foreach (k; 0 .. (rnd() % 5)) { a.mulUi(1000000007); a.addUi(rnd() % 1000); }
        foreach (k; 0 .. (rnd() % 4)) { b.mulUi(1000000007); b.addUi(rnd() % 1000); }
        if (b.isZero()) continue;
        Bigint4dpp q, r;
        a.tdivQR(b, q, r);
        Bigint4dpp check = q; check.mul(b); check.add(r);
        if (check.cmp(a) != 0 || r.cmpAbs(b) >= 0)
            assert(0, "random division check failed");
    }
}

void main()
{
    testBigint4dpp();
    testDivisionFuzz();
    testBigintX();
    writeln("BIGINT4DPP_ALL_OK");
}
