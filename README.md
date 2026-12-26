dlangplus
=========

**dlangplus** is a D-language fork of [LDC](https://github.com/ldc-developers/ldc),
the LLVM-based D compiler. It keeps the LDC compiler sources, DMD frontend,
druntime, Phobos, CMake build system, and test suites, while maintaining its
own repository configuration and CI.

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