dlangplus
=========

**dlangplus** is a D-language fork of [LDC](https://github.com/ldc-developers/ldc),
the LLVM-based D compiler. It keeps the LDC compiler sources, DMD frontend,
druntime, Phobos, CMake build system, and test suites, while maintaining its
own repository configuration. This repository currently does not use any CI
service.

The compiler uses the official DMD frontend for the D2 language and relies on
LLVM for code generation and optimization.

Building from source
--------------------

Requirements:

- CMake 3.16+ and Ninja
- A C++ compiler
- LLVM 18 or newer, including development headers and `llvm-config`
- A recent D host compiler (for example `ldmd2` from LDC)

Initialize the submodule and build:

```sh
git clone https://github.com/Cream-CN/dlangplus.git
cd dlangplus
git submodule update --init

cmake -S . -B build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DLLVM_ROOT_DIR=/usr/lib/llvm-18 \
  -DD_COMPILER=ldmd2 \
  -DLDC_LINK_MANUALLY=OFF

ninja -C build all ldc2-unittest all-test-runners
build/bin/ldc2 --version
```

Testing
-------

```sh
ctest --test-dir build --output-on-failure -R '^ldc2-unittest$'
ctest --test-dir build --output-on-failure -R '^dmd-testsuite$'
(cd build/tests && python3 runlit.py -v .)
ctest --test-dir build -j"$(nproc)" --output-on-failure --timeout 180 \
  -E 'dmd-testsuite|lit-tests|ldc2-unittest'
```

This repository currently does not use any CI service. Build and test steps
are run locally.

D++ language work
-----------------

[`docs/dpp-language-spec-v0.1.md`](docs/dpp-language-spec-v0.1.md) contains the
D++ language design specification (draft v0.1). The compiler currently
implements the following subset:

- Default no-GC policy: `new`, GC allocations and calls to `@usegc` functions
  are rejected outside an explicit `@usegc` context.
- `@usegc` on functions, declarations (`@usegc:`) and statement blocks, with
  `region` / `generational` / `incremental` / `default` / `none` variants
  (`none` behaves like `@nogc`). Declaration-level `@attribute:` forms
  (including `@usegc:`, `@safe:`, `@trusted:` and `@unsafe:`) apply to every
  following declaration in the enclosing scope. Runtime and standard library
  modules are temporarily exempt from the default policy so Phobos/druntime
  keep building.
- `-legacy-d` restores legacy D behavior, `-transition` downgrades D++ policy
  errors to warnings, `-Wdeprecated-nogc` warns on `@nogc`, and
  `-warn-redundant-usegc` warns when an `@usegc` function performs no GC
  operation and calls no `@usegc` function.
- `gcNew!T(args)` (explicit GC allocation, itself `@usegc`) and
  `allocNew!T(alloc, args)` (explicit allocator entry point).
- Scoped `@trusted { ... }` / `@trusted("reason") { ... }` blocks inside
  `@safe` functions temporarily opt out of `@safe` checks (for example to call
  a `@system` function), without affecting the surrounding `@safe` code.
- Predefined version identifiers: `Dpp` is defined in default D++ mode, and
  `DppTransition` is additionally defined with `-transition`. `-legacy-d`
  restores legacy D behavior and suppresses both identifiers.
- Compile-time contract diagnostics: `in` / `out` contract conditions that
  fold to a constant false value are rejected at compile time, including when
  contracts are kept enabled under `-release` with `-contracts=release`.
  `-legacy-d` disables this diagnostic.
- `@pure-safe` (implies `pure` and `@safe`) and `@trusted("reason")` (the
  reason must be a non-empty string literal). `@pure-safe` functions are
  checked for the full no-allocation contract: GC allocations (`new`, GC
  array/closure allocations, `gcNew`) and calls to `@usegc` functions are
  rejected even inside `@unsafe` or `@usegc` blocks, and combining
  `@pure-safe` with `@usegc` on the same function is an error. Explicit
  allocator entry points such as `allocNew` remain available to
  `@pure-safe` code. `-legacy-d` disables these checks and `-transition`
  downgrades them to warnings. `-check-trusted` audits
  `@trusted` declarations in user modules and rejects those without a
  non-empty reason; runtime modules (`object`, `core.*`, `std.*`, `rt.*`,
  `ldc.*`, `etc.*`) are exempt so druntime/Phobos keep building.
- `--dpp-metadata=<path>` writes structured metadata for every `@trusted`
  reason and annotated template (`@reason`/`@doc`) as JSON
  (`format: "dpp-metadata-v1"`, with `module`, `file`, `line`, `column`,
  `kind`, `name`, `reason`, and `doc` fields). Unannotated templates are not
  recorded, and no module-name exemption is applied, so a user module named
  `std.*` or `object` cannot silently bypass the export. Valid UTF-8 is
  preserved and stray non-UTF-8 bytes in strings or file names are emitted as
  `\u00XX` escapes so the JSON is always well-formed. A failure to open or
  write the metadata file fails the compilation.
- Template declarations and function templates accept `@reason("...")` and
  `@doc("...")` annotations (before or after the template constraint, or
  directly after the parameter list when there is no constraint). When a
  constraint fails, the diagnostic prints the reason and doc text; `-H` keeps
  the annotations in generated headers. Empty or non-string messages,
  messages containing NUL bytes, and duplicate annotations are rejected.
  Outside template declarations, `@reason`/`@doc` remain ordinary postfix
  user-defined attributes.
- Numeric narrowing conversions that lose range or precision (for example
  `double` to `float`, `long` to `double`, and signed/unsigned changes that
  cannot represent the source range) are rejected by default; use an explicit
  `cast` or `to!`. `-Wnarrowing` downgrades the diagnostic to a warning,
  `-legacy-d` disables the check, and `@unsafe` regions opt out. The
  compiler-inserted integral-to-`size_t` conversions for array subscripts
  and slice bounds are not diagnosed, so ordinary `a[i]` / `a[lo .. hi]`
  indexing keeps working.
- `-exceptions=off` rejects `throw` and `try`/`catch` at compile time.
- `-contracts=release` keeps function pre- and post-conditions enabled when
  compiling with `-release` (equivalent to `--enable-contracts=true`).
- Basic `own` / `borrow` ownership checking: contextual `own T` / `borrow T`
  modifiers are accepted on variables, parameters and function return types
  (without reserving `own` or `borrow` as identifiers elsewhere). Moving an
  `own` value into another `own` variable or `own` parameter marks the source
  moved; using it afterwards is an error. Implicitly copying an `own` value
  into a non-own variable/parameter or returning it without an `own` return
  type is rejected; `borrow` cannot be converted to `own`; returning a
  `borrow` of a local variable is rejected. `borrow` values cannot implicitly
  initialize, assign to, or be passed to plain variables/parameters, and
  `borrow` variables must be local automatic variables (not globals, statics,
  or aggregate fields). `-legacy-d` disables these checks.
- `@unsafe` opts out of D++ ownership checks and the default no-GC policy. It
  can be applied to a function, an aggregate, a statement block
  (`@unsafe { ... }`), or globally to a whole compilation unit with any of
  `@unsafe module name;`, a standalone `@unsafe;` declaration, `@unsafe:`, or
  `@unsafe { ... }` at module scope. Base D type checking and explicit D
  `@safe` checks are not disabled.
- `@safe` functions reject direct reads and writes of mutable `shared`
  variables unless they occur inside a `synchronized` statement (method calls
  on a shared receiver such as atomic primitives remain allowed). `@unsafe`
  blocks/functions and `-legacy-d` opt out of this check.
- `std.dpp.result` supplies `Result!(T, E)` for exception-free error handling
  as described in section 11 of the specification; it works under default
  no-GC mode and with `-exceptions=off`.

Library and package management
------------------------------

The compiler includes a first-pass library manager driven by `dpp.toml`.
Manifests are validated automatically when a `dpp.toml` is found next to the
single source file (or in the current directory), or explicitly with
`--dpp-manifest=<path>`. `--dpp-manifest-only` validates a manifest and exits
without compiling.

```toml
name = "demo"
version = "1.0.0"
target = "x86_64-linux"
capabilities = ["no-gc", "needs-io"]

[dependencies]
foo = "^1.2.0"
```

Supported manifest rules:

- `name`, `version` (semantic version `MAJOR.MINOR.PATCH` with optional
  pre-release/build metadata), `target`, and `capabilities` are mandatory.
  `capabilities` must be declared even when empty (`capabilities = []`).
  A `[package]` table is accepted as an alternative to top-level fields.
- Capability tags are `no-gc`, `needs-usegc`, `needs-rtti`,
  `needs-exceptions`, and `needs-io`. Unknown/duplicate tags and the
  `no-gc` + `needs-usegc` conflict are rejected.
- `needs-exceptions` is rejected when `-exceptions=off` is active;
  `needs-rtti` is rejected with `-fno-rtti`.
- When a manifest is active, a source function marked `@usegc` requires the
  `needs-usegc` capability in `dpp.toml`, and is forbidden in a `no-gc`
  package. A `no-gc` package also rejects GC operations and calls to
  `@usegc` functions even inside `@unsafe` scopes (the package contract is
  stronger than a local opt-out).
- `[dependencies]` entries use semantic-version requirements (`1.2.3`,
  `^1.2.0`, `~1.2.3`, `>=1.0.0, <2.0.0`, `*`). Vendored packages found at
  `vendor/<name>/dpp.toml` or `deps/<name>/dpp.toml` are validated for name,
  version, capability propagation (non-`no-gc` dependency capabilities must
  be declared by the depending package), and dependency cycles.
- An optional `dpp.lock` file in `[resolved]` form (`foo = "1.2.3"`) is
  checked for missing/unknown entries, semver compatibility, and agreement
  with vendored manifest versions. `--dpp-lock=<path>` selects an explicit
  lockfile.
- `--dpp-lock-write` generates or refreshes `dpp.lock` from the validated
  vendored manifests (sorted by dependency name), overwriting a stale lock. It
  combines with `--dpp-lock=<path>` to write elsewhere and with
  `--dpp-manifest-only` to stop after writing. Every required dependency must
  be vendored under `vendor/<name>/` or `deps/<name>/`; otherwise the command
  reports which dependency is missing and leaves the lockfile untouched.
- Cyclic module `import` graphs are rejected at compile time with the cycle
  path, e.g. `D++ cyclic import detected: a -> b -> c -> a`. Runtime and
  standard library modules are temporarily exempt so druntime/Phobos can be
  bootstrapped; `-legacy-d` restores legacy D behavior.

D++ interface files (`.dppi`)
-----------------------------

`.dppi` files are declaration-only module interfaces, searched before `.di`
and `.d` (and `package.dppi` before `package.di`/`package.d`).

- `ldc2 --dppi ...` generates a `.dppi` alongside each compiled module
  (use `-H<dir>`/`-H<file>` to choose the output location, as with `.di`).
- Interface files may contain declarations, imports, aliases, templates and
  aggregate definitions. Function bodies, `unittest` blocks, and static
  constructors/destructors are rejected with a compile-time error.
- Clients can import a module from its `.dppi` alone when the implementation
  source is unavailable, by placing the interface on the import path.
- Plain `-H` continues to emit legacy `.di` files.

Standard library additions
---------------------------

The following header-only libraries are part of the Phobos sources under
`runtime/phobos/std` (Boost Software License 1.0) and are picked up by the
regular `std/*.d` Phobos build glob:

- `std.dpp.result`: `Result!(T, E)` value-or-error type for exception-free
  error handling, including `ok`/`err` factories, `isOk`/`isErr`,
  `unwrap`/`unwrapOr`/`unwrapOrElse`/`expect`, `map`/`mapErr`,
  `andThen`/`orElse`, `match`/`matchVoid`, and the `isResult` trait. It is a
  plain value type usable from no-GC code and with `-exceptions=off`.
- `std.bigint4dpp`: arbitrary precision signed integers with a GMP-style API
  (`mpz_init`, `mpz_add`, `mpz_tdiv_qr`, `mpz_powm`, `mpz_gcd`, bit operations,
  string conversion in bases 2..62) plus D operator overloads. Large products
  use Karatsuba multiplication above a 32-limb threshold, and add/sub avoid
  copying their operand.
- `std.bigintx` (and `BigintX!Bits` in `std.bigint4dpp`): fixed-width integer
  types from 1 to 65536 bits (`UintX!Bits` / `IntX!Bits`), with Zig-like
  wrapping arithmetic and explicit-width parsing, conversion, bit operations
  and shifts.
- `std.realinf`: arbitrary precision binary floating point (`RealInf`) with
  per-value precision (default 256 bits), nearest-even rounding, exact decimal
  parsing/formatting, the four basic operations and scalar operands, `sqrt`,
  integer and real powers (`pow`), comparisons, IEEE-style zero/infinity/NaN
  values, and elementary transcendental functions: constants `pi`/`e`,
  `exp`, `ln`/`log`/`log10`/`log2`, `sin`/`cos`/`tan`,
  `asin`/`acos`/`atan`, `sinh`/`cosh`/`tanh`, plus free-function `exp(x)`.
  The exponent field is exposed as `binaryExp` (so it does not collide with
  the `exp()` method).
- `std.blas4dpp`: a compact quasi-Level-3 BLAS covering real and complex
  `gemm`, `symm`, `hemm`, `syrk`, `herk`, `syr2k`, `her2k`, `trmm` and `trsm`
  for single/double precision. It exports OpenBLAS-compatible Fortran symbols
  (`sgemm_` ... `ztrsm_`) and CBLAS symbols (`cblas_sgemm` ... `cblas_ztrsm`),
  supports row-major and column-major layouts, and also provides D-friendly
  typed wrappers. `gemm` uses a cache-blocked packed micro-kernel, and `symm`,
  `hemm`, `syrk`, `herk`, `syr2k` and `her2k` are lowered onto it; `trmm`/`trsm`
  only walk the active triangular region. Deliberately omitted as too niche:
  `gemm3m`, `gemmt`, packed storage variants and kernel entry points.

Adversarial hardening
---------------------

Malformed and extreme inputs are covered by the `ADVERSARIAL` suite in
`tests/stdcpp/adversarial.d`. The audit fixed Karatsuba scratch-buffer bounds
and negative two's-complement shifts/bit operations in `std.bigint4dpp`,
faster radix conversion for huge integers, exponent-overflow, precision and
decimal-conversion limits in `std.realinf`, unbounded recursion, malformed
numbers and huge numeric powers in `std.sympy4dpp`, and missing argument /
leading-dimension / CBLAS-order validation in `std.blas4dpp` (invalid enums
now return without aborting instead of raising `SwitchError`).

Run the new standard library regression tests with a host LDC compiler while
the local Phobos runtime has not been rebuilt:

```sh
LDC=/path/to/host/ldc2 tests/stdcpp/run.sh
```

Sympy4dpp symbolic algebra
--------------------------

`std.sympy4dpp` is a pure D++ SymPy-style symbolic algebra library.  The
entire engine lives in `runtime/phobos/std/sympy4dpp.d` and reuses the
extra standard libraries `std.bigint4dpp` (arbitrary-precision integers) and
`std.realinf` (arbitrary-precision floating point) for exact and numeric
work; it has no C/C++ or Boost dependency and is built automatically as
part of Phobos.

Common interfaces:

- Construction and parsing: `symbol`, `sym`, `symbols("x y")`, `integer`
  (`Integer`), `rational` (`Rational`), `parse` (`S`, `sympify`, `parse_expr`),
  constants `pi`, `E`, `I`, `func` and the operators `+ - * / ^^`.
- Elementary functions: `sin`, `cos`, `tan`, `cot`, `sec`, `csc`, `asin`,
  `acos`, `atan`, `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`, `exp`,
  `log`/`ln`, `sqrt`, `cbrt`, `root`, `Abs`/`abs`, `factorial`, `binomial`.
- Algebra: `expand`, `factor`, `simplify`, `cancel`, `together`, `apart`
  (partial fractions with distinct linear factors), `collect`, `coeff`,
  `degree`, `trigsimp`, `powsimp`, `ratsimp`, `radsimp`, and the `Poly` /
  `as_poly` wrapper (`degree`, `LC`, `coeff`, `coeffs`, `allCoeffs`,
  `asExpr`, `factor`, `eval`).
- Calculus and equations: `diff` (higher orders), `integrate` (indefinite
  subset: polynomials, linear powers, elementary functions, `1/(1+x^2)`,
  half-angle sine/cosine squares; unsupported forms remain `Integral(...)`),
  `limit` (direct substitution, removable rational singularities and basic
  trigonometric limits; unsupported forms remain `Limit(...)`), `series`
  (truncated Taylor polynomial without the big-O term), `solve` (linear,
  quadratic and factorable higher-degree polynomials, including `Eq(lhs,
  rhs)`), `subs` (expression, symbol and associative-array forms).
- Inspection and printing: `equals`, `has`, `hasSymbol`, `freeSymbols`,
  `isConstant`, `Expr.toString`, `Expr.latex`, `Expr.srepr`, `Expr.atoms`,
  `Expr.countOps`, and method forms such as `expr.expand()`, `expr.factor()`,
  `expr.simplify()`, `expr.diff(x)`, `expr.integrate(x)`, `expr.subs(x, 1)`,
  `expr.evalf(30)`.
- Numeric evaluation: `evalf`/`N` with arbitrary precision backed by
  `std.realinf`; exact rational special values of trigonometric functions at
  rational multiples of `pi`, square-root extraction (`sqrt(8) = 2*sqrt(2)`,
  `sqrt(-4) = 2*I`), rational-function cancellation and
  `sin(x)**2 + cos(x)**2 = 1` simplification.

Current limitations: no assumptions system, definite integrals, irreducible
higher-degree closed forms, general multivariate factorization, or full SymPy
API coverage.  `limit`/`series`/`apart` cover common cases and return
unevaluated or partly evaluated results otherwise; `tan` at a pole stays
unevaluated instead of producing `zoo`.  Unsupported operations raise a
`SympyException` where no safe symbolic representation exists.

Regression tests are part of `tests/stdcpp/run.sh` (`SYMPY4DPP` suite); the
Sympy4dpp suite is also verified with the D++ compiler in default no-GC mode.

Mixed C/C++ and D++ compilation
-------------------------------

With `--dpp-mixed`, C and C++ source files may be listed alongside `.d` files
on the driver command line. Recognized extensions are `.c` for C and `.cc`,
`.cpp`, `.cxx`, `.c++` and `.C` for C++. The driver compiles each mixed source
with Clang (`clang`/`clang++`) when available, falling back to GCC
(`gcc`/`g++`), then passes the resulting objects to the normal D++ linker:

```sh
ldc2 --dpp-mixed app.d helper.c helper.cpp -Iinclude -of=app
```

- `--dpp-mixed-cc=<path>` / `--dpp-mixed-cxx=<path>`, or `$DPP_CC` /
  `$DPP_CXX`, override compiler selection. Without them the driver prefers
  `clang`/`clang++` and falls back to `gcc`/`g++`/`c++`.
- D `-I` import directories are forwarded as C/C++ include paths; `-g` and the
  optimization level are mirrored, `-Xcc` compile flags are forwarded (linker-
  only switches are kept for the final link), and C++ sources default to
  `-std=c++17` unless a `-std=` flag is supplied through `-Xcc`.
- The C++ runtime (`-lstdc++`, or `-lc++` for `-stdlib=libc++`) is linked
  automatically when any C++ source is present. Mixed sources are compiled on
  GCC/Clang-style toolchains; MSVC targets are not supported yet.
- Without `--dpp-mixed`, existing LDC behavior (including ImportC for `.c`
  files) is unchanged.

The mixed-compilation regression test is `tests/mixed/run.sh`; the
`Sympy4dpp` suite is part of the pure-D `tests/stdcpp/run.sh`. If the local
Phobos runtime has not been rebuilt/installed, point `LDC_FLAGS` or `LDC` at a
host runtime:

```sh
LDC_FLAGS="-L=-L/path/to/host/ldc/lib" tests/mixed/run.sh
LDC=/path/to/host/ldc2 tests/stdcpp/run.sh
```

Not implemented yet: interprocedural detection of GC inside library functions
(such as `std.array.array` or GC-backed `to!string`), full ownership / borrow
lifetime and escape analysis (path-insensitive move state only, no automatic
scope-exit destruction, no `clone()`), class allocation policies,
`@runtimeReflect`, module partitions, registry-based dependency downloading,
incremental compilation/caching, and ABI work.

Run the D++ acceptance tests:

```sh
LDC="$PWD/build/bin/ldc2" tests/dpp/run.sh
LDC="$PWD/build/bin/ldc2" tests/dpp_lib/run.sh
```

Upstream
--------

This project is derived from LDC. Documentation, release history, and general
background are available in the [LDC wiki](https://wiki.dlang.org/LDC) and the
upstream [CHANGELOG.md](CHANGELOG.md).

License
-------

LDC and dlangplus are open source; the parts of the source code not
taken/adapted from other projects are BSD-licensed. See the `LICENSE` file for
details.