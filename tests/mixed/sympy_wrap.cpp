#include "sympy4dpp.hpp"

extern "C" int cpp_sympy_check() {
    using namespace sympy4dpp;
    auto x = symbol("x");
    auto expanded = expand(pow(add(x, integer(1)), integer(2)));
    return str(expanded) == "x**2 + 2*x + 1" ? 1 : 0;
}