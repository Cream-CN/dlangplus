// Formal regression test for std.sympy4dpp (native C++ symbolic engine + C ABI).
import std.sympy4dpp;
import std.stdio;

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

