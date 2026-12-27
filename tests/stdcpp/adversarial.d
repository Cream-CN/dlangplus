/**
 * Adversarial / malformed-input regression suite for D++ standard library
 * modules.  Every case here previously crashed, aborted, hung, or produced a
 * mathematically wrong answer during the "hack the standard library" audit.
 */
import std.bigint4dpp;
import std.bigintx;
import std.realinf;
import std.sympy4dpp;
import std.blas4dpp;
import std.stdio;

@usegc:

int checks = 0;
int failures = 0;

void check(bool cond, string what)
{
    checks++;
    if (!cond)
    {
        writeln("ADVERSARIAL FAIL: ", what);
        failures++;
    }
}

void checkEq(string got, string want, string what)
{
    checks++;
    if (got != want)
    {
        writeln("ADVERSARIAL FAIL: ", what, " got=", got, " want=", want);
        failures++;
    }
}

void checkRealNear(double got, double want, string what)
{
    double d = got - want;
    if (d < 0) d = -d;
    double s = 1.0 + (want < 0 ? -want : want);
    checks++;
    if (d > 1e-9 * s)
    {
        writeln("ADVERSARIAL FAIL: ", what, " got=", got, " want=", want);
        failures++;
    }
}

char[] repeatChar(char c, size_t n)
{
    char[] result = new char[n];
    result[] = c;
    return result;
}

bool bigintStringThrows(string s)
{
    try
    {
        auto x = Bigint4dpp.fromString(s);
        return false;
    }
    catch (Exception)
    {
        return true;
    }
}

bool sympyParseThrows(string s)
{
    try
    {
        auto e = parse(s);
        return false;
    }
    catch (Exception)
    {
        return true;
    }
}

void main()
{
    // ---- std.bigint4dpp: Karatsuba allocation bounds ----
    {
        Bigint4dpp p = Bigint4dpp(2);
        p.powUi(10000);
        check(p.bitLength() == 10001, "Bigint4dpp 2^10000 bitLength");
        check(p.toString(10).length == 3011, "Bigint4dpp 2^10000 decimal length");
        check(p.toString(16).length == 2501, "Bigint4dpp 2^10000 hex length");
        // A second large multiplication stresses the recursive path again.
        Bigint4dpp q = Bigint4dpp.copyOf(p);
        q.mul(p);
        check(q.bitLength() == 20001, "Bigint4dpp 2^10000 * 2^10000 bitLength");
    }

    // ---- std.bigint4dpp: negative shift and two's-complement bit access ----
    {
        Bigint4dpp m1 = Bigint4dpp(-1);
        checkEq((m1 >> 2).toString(), "-1", "Bigint4dpp -1 >> 2");
        Bigint4dpp m2 = Bigint4dpp(-2);
        check(!m2.testBit(0) && m2.testBit(1) && m2.testBit(2), "Bigint4dpp -2 testBit");
        Bigint4dpp m3 = Bigint4dpp(-3);
        check(m3.testBit(0) && !m3.testBit(1) && m3.testBit(2), "Bigint4dpp -3 testBit");
        Bigint4dpp m4 = Bigint4dpp(-4);
        m4.setBit(0);
        checkEq(m4.toString(), "-3", "Bigint4dpp -4 setBit(0)");
        Bigint4dpp m5 = Bigint4dpp(-1);
        m5.clrBit(0);
        checkEq(m5.toString(), "-2", "Bigint4dpp -1 clrBit(0)");
        Bigint4dpp m6 = Bigint4dpp(-4);
        m6.combit(0);
        checkEq(m6.toString(), "-3", "Bigint4dpp -4 combit(0)");
    }

    // ---- std.bigint4dpp: malformed strings throw catchable exceptions ----
    {
        check(bigintStringThrows(""), "Bigint4dpp empty string throws");
        check(bigintStringThrows("xyz"), "Bigint4dpp invalid digits throw");
        check(bigintStringThrows("12x"), "Bigint4dpp trailing invalid throw");
        check(bigintStringThrows("--1"), "Bigint4dpp double sign throw");
    }

    // ---- std.bigintx: wrapping, signed shifts, extremes ----
    {
        alias U8 = UintX!8;
        alias S8 = IntX!8;
        checkEq(U8(-1).toString(), "255", "UintX!8(-1) wrap");
        checkEq(U8.fromString("-129").toString(), "127", "UintX!8 fromString negative");
        checkEq(U8.fromBigint(Bigint4dpp(-300)).toString(), "212", "UintX!8 fromBigint negative");
        checkEq(S8.maxValue().toString(), "127", "IntX!8 max");
        checkEq(S8.minValue().toString(), "-128", "IntX!8 min");
        checkEq((S8(-128) >> 1).toString(), "-64", "IntX!8 -128 >> 1");
        checkEq((S8(-1) >> 1000).toString(), "-1", "IntX!8 -1 >> 1000");
        checkEq((S8(-1) << 1).toString(), "-2", "IntX!8 -1 << 1");
        checkEq((S8.maxValue() + 1).toString(), "-128", "IntX!8 max+1 wraps");
        checkEq((S8.minValue() - 1).toString(), "127", "IntX!8 min-1 wraps");
        check((S8(-1) < S8(1)), "IntX!8 signed compare");
        check(!(U8(255) == -1), "UintX!8 unsigned compare");
        alias U64K = UintX!65536;
        auto big = U64K(-1);
        check(big.bitLength() == 65536, "UintX!65536(-1) bitLength");
        check(big.testBit(0) && big.testBit(65535), "UintX!65536(-1) bits");
        auto high = U64K.one() << 65535;
        check(high.bitLength() == 65536 && high.testBit(65535), "UintX!65536 1<<65535");
        check((U8(1) << 1000).isZero(), "UintX!8 oversized shift -> zero");
    }

    // ---- std.realinf: extreme exponents, precision clamp, formatting limits ----
    {
        auto two = RealInf.fromString("2", 128);
        auto negPow = two.pow(long.min);
        check(negPow.isZero(), "RealInf 2^long.min == 0");
        auto posPow = two.pow(long.max);
        bool posPowConversionThrew = false;
        try
        {
            auto s = posPow.toDecimalString(8);
            check(s.length > 0, "RealInf 2^long.max formatting result");
        }
        catch (RealInfException)
        {
            posPowConversionThrew = true;
        }
        check(posPowConversionThrew || posPow.kind == RealInf.Kind.infinity || posPow.kind == RealInf.Kind.finite,
              "RealInf 2^long.max does not crash");

        bool threw = false;
        try
        {
            auto s = RealInf.fromString("1", 128).toDecimalString(size_t.max);
            check(false, "toDecimalString(size_t.max) should throw");
        }
        catch (RealInfException)
        {
            threw = true;
        }
        check(threw, "toDecimalString(size_t.max) throws catchable RealInfException");
        threw = false;
        try
        {
            auto s = RealInf.fromString("1", 128).toDecimalString(1_000_001);
            check(false, "toDecimalString(1000001) should throw");
        }
        catch (RealInfException)
        {
            threw = true;
        }
        check(threw, "toDecimalString above digit limit throws");
        threw = false;
        try
        {
            auto r = RealInf.fromString("1e184467440737095516160", 128);
            check(false, "out-of-range decimal exponent should throw");
        }
        catch (RealInfException)
        {
            threw = true;
        }
        check(threw, "fromString out-of-range exponent throws");

        check(RealInf(size_t.max).prec == (1 << 22), "RealInf precision clamped");
        check(RealInf.fromString("1.5", 0).prec >= 2, "RealInf precision lower clamp");

        // Public raw fields can hold extreme exponents; operations must not
        // overflow signed arithmetic or attempt huge allocations.
        RealInf r;
        r.prec = 256;
        r.mant = Bigint4dpp(1);
        r.binaryExp = long.max;
        r.kind = RealInf.Kind.finite;
        RealInf s;
        s.prec = 256;
        s.mant = Bigint4dpp(3);
        s.binaryExp = long.min;
        s.kind = RealInf.Kind.finite;
        check(r.cmp(s) == 1, "RealInf raw extreme compare r>s");
        check(s.cmp(r) == -1, "RealInf raw extreme compare s<r");
        auto sum = r + s;
        check(sum.kind == RealInf.Kind.finite, "RealInf raw extreme add kind");
        auto diff = r - r;
        check(diff.isZero(), "RealInf raw extreme r-r == 0");
        auto zeroProduct = r * 0;
        check(zeroProduct.isZero(), "RealInf raw extreme r*0 == 0");
        bool rawStrThrew = false;
        try
        {
            auto t = r.toDecimalString(8);
            rawStrThrew = true; // let it be either a string or a catchable exception
        }
        catch (RealInfException)
        {
            rawStrThrew = true;
        }
        check(rawStrThrew, "RealInf raw extreme toDecimalString safe");

        RealInf raw = RealInf(256);
        raw.prec = size_t.max;
        raw.mant = Bigint4dpp(1);
        raw.binaryExp = 0;
        auto rawAdded = raw + RealInf.fromLong(1, 256);
        check(rawAdded.isFinite(), "RealInf raw huge prec arithmetic safe");
    }

    // ---- std.sympy4dpp: parser depth, malformed numbers, huge powers ----
    {
        string deepParen = cast(string)(repeatChar('(', 50000) ~ "x" ~ repeatChar(')', 50000));
        check(sympyParseThrows(deepParen), "SymPy 50000 nested parens throws");
        char[] funcBuf;
        funcBuf ~= "sin(";
        foreach (_; 1 .. 50000) funcBuf ~= "sin(";
        funcBuf ~= "x";
        foreach (_; 0 .. 50000) funcBuf ~= ")";
        check(sympyParseThrows(cast(string) funcBuf), "SymPy 50000 nested sin throws");
        check(sympyParseThrows("1.2.3"), "SymPy 1.2.3 rejected");
        check(sympyParseThrows("1..2"), "SymPy 1..2 rejected");
        check(sympyParseThrows("1...2"), "SymPy 1...2 rejected");
        check(sympyParseThrows("2^33554431"), "SymPy 2^33554431 rejected by result bound");
        check(sympyParseThrows("2^33554432"), "SymPy 2^33554432 rejected by exponent bound");
        check(sympyParseThrows("x^2 + "), "SymPy incomplete expression throws");
        check(sympyParseThrows("sin("), "SymPy incomplete call throws");
        auto x = parse("x");
        checkEq(diff(x ^^ 2, x).toString(), "2*x", "SymPy normal parse/diff after guards");
        // A valid power below the new bound still evaluates exactly.
        auto p = parse("2^100000");
        check(p.toString().length == 30103, "SymPy 2^100000 evaluates");
    }

    // ---- std.blas4dpp: invalid enum / dimensions / leading dimensions ----
    {
        double[4] A = [1, 2, 3, 4];
        double[4] B = [1, 0, 0, 1];
        double[4] C = [7, 8, 9, 10];
        double[4] C0 = C;
        // Invalid trans enum used to abort via SwitchError in final switch.
        gemm!double(BlasLayout.rowMajor, 999, CblasNoTrans, 2, 2, 2,
                    1.0, A.ptr, 2, B.ptr, 2, 0.0, C.ptr, 2);
        check(C[] == C0[], "BLAS invalid trans enum is a no-op");
        // Invalid CBLAS order used to be silently treated as row-major.
        cblas_dgemm(12345, CblasNoTrans, CblasNoTrans, 2, 2, 2,
                    1.0, A.ptr, 2, B.ptr, 2, 0.0, C.ptr, 2);
        check(C[] == C0[], "BLAS invalid order is a no-op");
        // Bad leading dimensions must be rejected before indexing.
        cblas_dgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, 2, 2, 2,
                    1.0, A.ptr, 1, B.ptr, 2, 0.0, C.ptr, 2);
        check(C[] == C0[], "BLAS invalid lda is a no-op");
        cblas_dgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, 2, 2, 2,
                    1.0, A.ptr, 2, B.ptr, 1, 0.0, C.ptr, 2);
        check(C[] == C0[], "BLAS invalid ldb is a no-op");
        cblas_dgemm(CblasColMajor, CblasNoTrans, CblasNoTrans, 2, 2, 2,
                    1.0, A.ptr, 2, B.ptr, 2, 0.0, C.ptr, 1);
        check(C[] == C0[], "BLAS invalid ldc is a no-op");
        double[2] X = [11, 12];
        double[2] X0 = X;
        trmm!double(BlasLayout.colMajor, CblasLeft, 77, CblasNoTrans, CblasNonUnit,
                    2, 1, 1.0, A.ptr, 2, X.ptr, 2);
        check(X[] == X0[], "BLAS invalid uplo is a no-op");
        trsm!double(BlasLayout.colMajor, CblasLeft, CblasUpper, CblasNoTrans, 77,
                    2, 1, 1.0, A.ptr, 2, X.ptr, 2);
        check(X[] == X0[], "BLAS invalid diag is a no-op");
        // Zero-dimension edge cases with null pointers remain allowed.
        cblas_dgemm(CblasColMajor, CblasNoTrans, CblasTrans, 2, 2, 0,
                    1.5, null, 2, null, 2, -1.0, C.ptr, 2);
        cblas_dgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, 0, 2, 3,
                    1.5, null, 3, null, 2, 2.0, C.ptr, 2);
        double[4] C2 = [1, 2, 3, 4];
        cblas_dgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, 2, 2, 2,
                    1.0, A.ptr, 2, B.ptr, 2, 0.0, C2.ptr, 2);
        checkRealNear(C2[0], 1.0, "BLAS valid dgemm still works [0]");
        checkRealNear(C2[1], 2.0, "BLAS valid dgemm still works [1]");
        checkRealNear(C2[2], 3.0, "BLAS valid dgemm still works [2]");
        checkRealNear(C2[3], 4.0, "BLAS valid dgemm still works [3]");
    }

    if (failures == 0)
        writeln("ADVERSARIAL_ALL_OK checks=", checks);
    else
    {
        writeln("ADVERSARIAL_FAILED failures=", failures, " checks=", checks);
        assert(0);
    }
}
