// Formal regression test for std.sympy4dpp (native C++ symbolic engine + C ABI).
import std.sympy4dpp;
import std.stdio;

@usegc:

void expect(string got, string want, string what) {
    if (got != want) {
        writeln("FAIL ", what, ": got `", got, "` want `", want, "`");
        assert(0);
    }
}

void expect(bool ok, string what) {
    if (!ok) {
        writeln("FAIL ", what);
        assert(0);
    }
}

void testConstructorsAndPrinting() {
    auto x = symbol("x");
    auto y = sym("y");
    expect(x.toString(), "x", "symbol");
    expect(integer(42).toString(), "42", "integer long");
    expect(integer("-123456789012345678901234567890").toString(),
           "-123456789012345678901234567890", "integer big");
    expect(rational(6, 8).toString(), "3/4", "rational normalize");
    expect(rational("-4", "6").toString(), "-2/3", "rational negative");
    expect(parse("2x + 3(x + 1)").toString(), "5*x + 3", "implicit multiplication");
    expect(parse("x^2 + 2*x + 1").toString(), "x**2 + 2*x + 1", "parse power");
    expect(parse("0.5*x").toString(), "x/2", "decimal rational parse");
    expect(parse("sqrt(8)").toString(), "2*sqrt(2)", "sqrt extraction");
    expect(parse("sqrt(-4)").toString(), "2*I", "imaginary root");
    expect(parse("sin(pi/4)").toString(), "sqrt(2)/2", "special trig");
    expect(parse("cos(-x)").toString(), "cos(x)", "cos even");
    expect(parse("sin(-x)").toString(), "-sin(x)", "sin odd");
    expect(parse("2*(x + 1)").toString(), "2*x + 2", "numeric distribution");
    expect(parse("(x - y)*(x + y)").toString(), "(x - y)*(x + y)", "factor print order");

    // D operator overloading.
    expect(((2 * x) + (x - 3) - (x * y / 2)).toString(),
           "-x*y/2 + 3*x - 3", "operators");
    expect((x ^^ 3).toString(), "x**3", "power operator");
    expect((x ^^ 2 + 2 * x + 1).toString(), "x**2 + 2*x + 1", "mixed operators");
    expect((-x).toString(), "-x", "unary minus");
    expect((+x).toString(), "x", "unary plus");

    auto a = x + 1;
    auto b = parse("x + 1");
    expect(a == b, "structural equality");
    expect(equals(a, b), "equals helper");
    expect(a != x + 2, "not equal");
    expect(hasSymbol(a, "x"), "hasSymbol x");
    expect(!hasSymbol(a, "y"), "hasSymbol y absent");
}

void testExpandFactorSimplify() {
    auto x = symbol("x");
    auto y = symbol("y");

    expect(expand((x + y) ^^ 3).toString(),
           "x**3 + 3*x**2*y + 3*x*y**2 + y**3", "expand cube");
    expect(expand(parse("(x - 1)*(x + 1)")).toString(),
           "x**2 - 1", "expand difference of squares");
    expect(expand(parse("2*(x + 1)")).toString(), "2*x + 2", "expand distribution");

    expect(factor(parse("x**2 - 5*x + 6")).toString(),
           "(x - 3)*(x - 2)", "factor monic");
    expect(factor(parse("2*x**2 + 5*x + 2")).toString(),
           "(x + 2)*(2*x + 1)", "factor non-monic");
    expect(factor(parse("6*x*y + 9*x")).toString(),
           "3*x*(2*y + 3)", "factor common monomial");
    expect(factor(parse("x**2 - y**2")).toString(),
           "(x - y)*(x + y)", "factor squares difference");
    expect(factor((x + 1) ^^ 2).toString(), "(x + 1)**2", "factor perfect power");
    expect(factor(parse("x**3 - 6*x**2 + 11*x - 6")).toString(),
           "(x - 3)*(x - 2)*(x - 1)", "factor cubic");
    expect(factor(parse("2*x + 2")).toString(), "2*(x + 1)", "factor integer gcd");

    expect(simplify(parse("(x**2 - 1)/(x - 1)")).toString(),
           "x + 1", "simplify rational");
    expect(simplify(parse("(x**3 - 1)/(x - 1)")).toString(),
           "x**2 + x + 1", "simplify cubic rational");
    expect(simplify(parse("sin(x)**2 + cos(x)**2")).toString(),
           "1", "trig identity");
    expect(simplify(parse("cos(x)**2 + sin(x)**2 + x")).toString(),
           "x + 1", "trig identity with term");
    expect(cancel(parse("(x**2 - 4)/(x - 2)")).toString(), "x + 2", "cancel");

    expect(subs(parse("x**2 + 2*x + 1"), x, integer(3)).toString(),
           "16", "subs constant");
    auto subbed = subs(parse("x**2 + y"), x, y + 1);
    expect(subbed.toString(), "(y + 1)**2 + y", "subs expression");
    expect(expand(subbed).toString(), "y**2 + 3*y + 1", "expand subs expression");
}

void testCalculus() {
    auto x = symbol("x");

    expect(diff(x ^^ 2 * parse("sin(x)"), x).toString(),
           "x**2*cos(x) + 2*x*sin(x)", "diff product");
    expect(diff(diff(x ^^ 3, x), x).toString(), "6*x", "diff twice");
    expect(diff(x ^^ 3, x, 2).toString(), "6*x", "diff order 2");
    expect(diff(parse("exp(x) + log(x) + sin(x)"), x).toString(),
           "1/x + cos(x) + exp(x)", "diff elementary");
    expect(diff(parse("sqrt(x)"), x).toString(), "1/(2*sqrt(x))", "diff sqrt");
    expect(diff(parse("1/x"), x).toString(), "-1/x**2", "diff reciprocal");

    expect(integrate(parse("x**2 + exp(x) + 1/x"), x).toString(),
           "x**3/3 + exp(x) + log(x)", "integrate basics");
    expect(integrate(parse("cos(2*x)"), x).toString(), "sin(2*x)/2", "integrate cos linear");
    expect(integrate(parse("1/(1 + x**2)"), x).toString(), "atan(x)", "integrate atan");
    expect(integrate(parse("sin(x)**2"), x).toString(),
           "x/2 - sin(x)*cos(x)/2", "integrate sin squared");
    expect(integrate(parse("2*x + 3"), x).toString(), "x**2 + 3*x", "integrate linear");
    // Unsupported integrals stay unevaluated as Integral(...) terms.
    expect(integrate(parse("exp(x**2)"), x).toString().length > 0, "integrate fallback");
}

void testSolveAndEvalf() {
    auto x = symbol("x");
    auto y = symbol("y");

    auto roots1 = solve(parse("2*x + 4"), x);
    expect(roots1.length == 1, "linear root count");
    expect(roots1[0].toString(), "-2", "linear root");

    auto roots2 = solve(parse("x**2 - 5*x + 6"), x);
    expect(roots2.length == 2, "quadratic root count");
    expect(roots2[0].toString(), "2", "quadratic root 1");
    expect(roots2[1].toString(), "3", "quadratic root 2");

    auto rootsSqrt = solve(parse("x**2 - 2"), x);
    expect(rootsSqrt.length == 2, "sqrt root count");
    expect(rootsSqrt[0].toString(), "-sqrt(2)", "sqrt root 1");
    expect(rootsSqrt[1].toString(), "sqrt(2)", "sqrt root 2");

    auto rootsSym = solve(parse("x**2 + y*x + 1"), x);
    expect(rootsSym.length == 2, "symbolic quadratic count");
    expect(rootsSym[0].toString(), "-y/2 - sqrt(y**2 - 4)/2", "symbolic root 1");
    expect(rootsSym[1].toString(), "-y/2 + sqrt(y**2 - 4)/2", "symbolic root 2");

    auto rootsCubic = solve(parse("x**3 - 6*x**2 + 11*x - 6"), x);
    expect(rootsCubic.length == 3, "cubic root count");
    expect(rootsCubic[0].toString(), "1", "cubic root 1");
    expect(rootsCubic[1].toString(), "2", "cubic root 2");
    expect(rootsCubic[2].toString(), "3", "cubic root 3");

    expect(evalf(parse("sqrt(2)"), 15), "1.41421356237310", "evalf sqrt2 15");
    expect(evalf(parse("pi"), 30), "3.14159265358979323846264338328", "evalf pi 30");
    expect(evalf(parse("E"), 20), "2.7182818284590452354", "evalf e");
    expect(evalf(parse("-1/3"), 10), "-0.3333333333", "evalf negative rational");
}

void testBigIntegersAndErrors() {
    auto x = symbol("x");
    auto y = symbol("y");

    auto big = integer("123456789012345678901234567890");
    auto e = (x + 2) + (y - 1) * big;
    expect(evalf(parse("sqrt(2)*sqrt(3)"), 12), "2.44948974278", "evalf sqrt6");
    expect(expand(e).toString(),
           "x + 123456789012345678901234567890*y - 123456789012345678901234567888",
           "big integer expansion");
    expect((big * big).toString(),
           "15241578753238836750495351562536198787501905199875019052100",
           "big integer multiplication");

    bool threw = false;
    try {
        parse("1/0");
    } catch (SympyException ex) {
        threw = true;
    }
    expect(threw, "division by zero throws");

    threw = false;
    try {
        parse("(x + 1");
    } catch (SympyException ex) {
        threw = true;
    }
    expect(threw, "parse error throws");

    threw = false;
    try {
        solve(parse("sin(x)"), x);
    } catch (SympyException ex) {
        threw = true;
    }
    expect(threw, "non-polynomial solve throws");
}


void testCommonInterfaces() {
    auto x = symbol("x");
    auto y = symbol("y");

    auto syms = symbols("x, y");
    expect(syms.length == 2, "symbols count");
    expect(syms[0] == x && syms[1] == y, "symbols values");
    expect(pi.toString(), "pi", "pi property");
    expect(E.toString(), "E", "E property");
    expect(I.toString(), "I", "I property");

    expect(sin(pi / 6).toString(), "1/2", "sin pi/6");
    expect(cos(pi / 3).toString(), "1/2", "cos pi/3");
    expect(tan(pi / 4).toString(), "1", "tan pi/4");
    expect(sin(pi / 2).toString(), "1", "sin pi/2");
    expect(cos(pi).toString(), "-1", "cos pi");
    expect(sin(2 * pi).toString(), "0", "sin 2pi");
    expect(tan(pi / 2).toString(), "tan(pi/2)", "tan pole stays unevaluated");
    expect(sqrt(8).toString(), "2*sqrt(2)", "sqrt function");
    expect(cbrt(8).toString(), "2", "cbrt function");
    expect(root(16, 4).toString(), "2", "root function");
    expect(factorial(10).toString(), "3628800", "factorial");
    expect(binomial(10, 3).toString(), "120", "binomial");
    expect(Abs(rational(-3, 4)).toString(), "3/4", "Abs");

    expect(limit(sin(x) / x, x, 0).toString(), "1", "limit sin(x)/x");
    expect(limit((x ^^ 2 - 1) / (x - 1), x, 1).toString(), "2", "limit removable");
    expect(limit(exp(-x), x, 0).toString(), "1", "limit exp(-x)");
    expect(series(sin(x), x, 0, 6).toString(),
           "x**5/120 - x**3/6 + x", "series sin");
    expect(series(cos(x), x, 0, 6).toString(),
           "x**4/24 - x**2/2 + 1", "series cos");
    expect(series(exp(x), x, 0, 5).toString(),
           "x**4/24 + x**3/6 + x**2/2 + x + 1", "series exp");

    expect(together(1 / x + 1 / y).toString(), "(x + y)/(x*y)", "together");
    expect(apart((2 * x + 3) / ((x + 1) * (x + 2)), x).toString(),
           "1/(x + 1) + 1/(x + 2)", "apart");
    expect(collect((x + 1) ^^ 2 + y * x, x).toString(),
           "x**2 + x*(y + 2) + 1", "collect");
    expect(trigsimp(sin(x) ^^ 2 + cos(x) ^^ 2 + x).toString(), "x + 1", "trigsimp");
    expect(powsimp(parse("(x*y)**2")).toString(), "x**2*y**2", "powsimp");
    expect(ratsimp((x ^^ 2 - 1) / (x - 1)).toString(), "x + 1", "ratsimp");

    auto p = as_poly(x ^^ 3 - 6 * x ^^ 2 + 11 * x - 6, x);
    expect(p.degree() == 3, "Poly degree");
    expect(p.LC().toString(), "1", "Poly LC");
    expect(p.coeff(2).toString(), "-6", "Poly coeff");
    expect(p.coeffs().length == 4 && p.coeffs()[0].toString() == "1" &&
           p.coeffs()[3].toString() == "-6", "Poly coeffs");
    expect(p.allCoeffs().length == 4 && p.allCoeffs()[1].toString() == "-6",
           "Poly allCoeffs");
    expect(p.factor().toString(), "(x - 3)*(x - 2)*(x - 1)", "Poly factor");
    expect(p.eval(2).toString(), "0", "Poly eval");
    expect(p.asExpr().toString(), "x**3 - 6*x**2 + 11*x - 6", "Poly asExpr");

    auto roots = solve(Eq(x ^^ 2, 4), x);
    expect(roots.length == 2 && roots[0].toString() == "-2" && roots[1].toString() == "2",
           "Eq solve");
    auto eq = Eq(x ^^ 2, 4);
    expect(lhs(eq) == x ^^ 2 && rhs(eq) == integer(4), "Eq lhs/rhs");

    expect(((x + 1) ^^ 2 / (y - 1)).latex(), "\\frac{\\left(x + 1\\right)^{2}}{y - 1}",
           "latex");
    expect((x + 1).srepr(), "Add(Integer(1), Symbol('x'))", "srepr");
    expect((x * y + sin(x)).freeSymbols().length == 2, "freeSymbols");
    expect((x + 1).atoms().length == 2, "atoms");
    expect(((x + 1) ^^ 2).countOps() == 5, "countOps");

    expect((x + y).subs(x, 10).toString(), "y + 10", "subs long");
    expect(((x + 1) ^^ 2).expand().toString(), "x**2 + 2*x + 1", "method expand");
    expect(((x ^^ 2 - 1) / (x - 1)).simplify().toString(), "x + 1", "method simplify");
    expect(((x + 1) ^^ 2).diff(x).toString(), "2*x + 2", "method diff");
    expect((1 / (1 + x)).integrate(x).toString(), "log(x + 1)", "method integrate");

    expect(evalf(sin(1), 20), "0.84147098480789650665", "evalf sin(1)");
    expect(evalf(exp(1), 20), "2.7182818284590452354", "evalf exp(1)");
    expect(evalf(log(2), 20), "0.69314718055994530942", "evalf log(2)");
    expect(evalf(atan(1), 20), "0.78539816339744830962", "evalf atan(1)");
    expect(evalf(0, 5), "0.0000", "evalf zero");
    expect(evalf(12345, 3), "12345", "evalf integer");
    expect(evalf(sqrt(2), 50),
           "1.4142135623730950488016887242096980785696718753769",
           "evalf sqrt2 50 digits");
}

void main() {
    testCommonInterfaces();
    testConstructorsAndPrinting();
    testExpandFactorSimplify();
    testCalculus();
    testSolveAndEvalf();
    testBigIntegersAndErrors();
    writeln("SYMPY4DPP_ALL_OK");
}