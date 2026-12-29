module attrs_ir;

@_Dlangplus_Inline_
int add(int a, int b) { return a + b; }

@_Dlangplus_unInline_
int noinl(int a) { return a * 3; }

@_Dlangplus_Pure_
int pureRead(ref int x) { return x + 1; }

@_Dlangplus_Const_
int pureConst(int a) { return a + 1; }

[[nodiscard]]
int nd() { return 7; }

@_Dlangplus_noDiscard_("use it")
int nd2() { return 8; }

@_Dlangplus_Used_
int usedGlobal = 9;

@_Dlangplus_Used_
int usedfn(int x) { return x ^ 1; }

@_Dlangplus_PackedStruct_
struct Packed { byte a; int b; }
static assert(Packed.sizeof == 5);
static assert(Packed.b.offsetof == 1);
Packed makePacked() { Packed p; p.a = 1; p.b = 0x11223344; return p; }

@_Dlangplus_noAlias_
int* makePtr(int* p) { return p; }

__gshared int globalPtrTarget;
@_Dlangplus_unnull_ __gshared int* globalPtr = &globalPtrTarget;
@_Dlangplus_RestrictPoint_ __gshared int* globalRestrictPtr = &globalPtrTarget;

void take(@_Dlangplus_unnull_ int* p, @_Dlangplus_RestrictPoint_ int* q) {
    @_Dlangplus_unnull_ int* local = p;
    @_Dlangplus_RestrictPoint_ int* localRestrict = q;
    *local = *localRestrict;
}

@__llvmattribute__("nounwind")
int llvma() { return 1; }

int moduleGlobal = 10;

void setGlobal() {
    _Global_ moduleGlobal = moduleGlobal + 1;
}

int main() {
    int x = 2;
    cast(void) nd();
    return add(x, 3) + pureRead(x) + pureConst(4) + nd2();
}
