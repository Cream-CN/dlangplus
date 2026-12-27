/* Regression test for the Sympy4dpp C ABI (sympy4dpp_c.h). */
#include "sympy4dpp_c.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

static void expect_str(const sp4d_expr *e, const char *want,
                       const char *what) {
    char *got = sp4d_str(e);
    if (!got || strcmp(got, want) != 0) {
        fprintf(stderr, "FAIL %s: got `%s`, want `%s`\n", what,
                got ? got : "(null)", want);
        assert(0);
    }
    sp4d_free_string(got);
}

int main(void) {
    sp4d_expr *x = sp4d_symbol("x");
    sp4d_expr *y = sp4d_symbol("y");
    sp4d_expr *one = sp4d_integer(1);
    sp4d_expr *two = sp4d_integer(2);

    sp4d_expr *x_plus_1 = sp4d_add(x, one);
    sp4d_expr *square = sp4d_pow(x_plus_1, two);
    sp4d_expr *expanded = sp4d_expand(square);
    expect_str(expanded, "x**2 + 2*x + 1", "expand");

    sp4d_expr *diff = sp4d_diff(square, x, 1);
    expect_str(diff, "2*x + 2", "diff");
    sp4d_expr *second = sp4d_diff(square, x, 2);
    expect_str(second, "2", "diff order 2");

    sp4d_expr *poly = sp4d_parse("x**2 - 5*x + 6");
    sp4d_expr *factored = sp4d_factor(poly);
    expect_str(factored, "(x - 3)*(x - 2)", "factor");

    sp4d_expr *rational = sp4d_parse("(x**2 - 1)/(x - 1)");
    sp4d_expr *simplified = sp4d_simplify(rational);
    expect_str(simplified, "x + 1", "simplify");

    sp4d_expr *integral = sp4d_integrate(sp4d_parse("x**2 + exp(x) + 1/x"), x);
    expect_str(integral, "x**3/3 + exp(x) + log(x)", "integrate");

    sp4d_expr_list roots = {0};
    assert(sp4d_solve(sp4d_parse("x**2 - 2"), x, &roots) == 0);
    assert(roots.count == 2);
    expect_str(roots.items[0], "-sqrt(2)", "solve root 0");
    expect_str(roots.items[1], "sqrt(2)", "solve root 1");
    sp4d_expr_list_free(&roots);

    sp4d_expr *big = sp4d_integer_str("123456789012345678901234567890");
    sp4d_expr *big_sq = sp4d_mul(big, big);
    expect_str(big_sq,
               "15241578753238836750495351562536198787501905199875019052100",
               "big int multiply");

    char *pi_digits = sp4d_evalf(sp4d_parse("pi"), 15);
    assert(pi_digits != NULL);
    assert(strcmp(pi_digits, "3.14159265358979") == 0);
    sp4d_free_string(pi_digits);

    /* Errors: division by zero yields NULL and a thread-local message. */
    sp4d_expr *bad = sp4d_div(one, sp4d_integer(0));
    assert(bad == NULL);
    assert(sp4d_last_error() != NULL && sp4d_last_error()[0] != '\0');

    /* Substitution and equality. */
    sp4d_expr *substituted = sp4d_subs(square, x, sp4d_integer(3));
    expect_str(substituted, "16", "subs");
    assert(sp4d_equals(sp4d_add(x, y), sp4d_parse("x + y")) != 0);
    assert(sp4d_has_symbol(square, "x") != 0);
    assert(sp4d_has_symbol(square, "y") == 0);

    sp4d_free(substituted);
    sp4d_free(big_sq);
    sp4d_free(big);
    sp4d_free(integral);
    sp4d_free(simplified);
    sp4d_free(rational);
    sp4d_free(factored);
    sp4d_free(poly);
    sp4d_free(second);
    sp4d_free(diff);
    sp4d_free(expanded);
    sp4d_free(square);
    sp4d_free(x_plus_1);
    sp4d_free(two);
    sp4d_free(one);
    sp4d_free(y);
    sp4d_free(x);

    printf("SYMPY4DPP_C_ALL_OK\n");
    return 0;
}