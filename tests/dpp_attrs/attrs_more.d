module attrs_more;

__gshared int target;
@_Dlangplus_unnull_ __gshared int* gp = &target;

int loadGlobal() { return *gp; }

void restrictLocal(@_Dlangplus_RestrictPoint_ int* a,
                   @_Dlangplus_RestrictPoint_ int* b) {
    @_Dlangplus_RestrictPoint_ int* c = a;
    @_Dlangplus_RestrictPoint_ int* d = b;
    *c = *d;
}

[[nodiscard]]
struct S { int x; }

[[nodiscard("why")]]
enum E { x }

[[nodiscard]]
class C { int x; }

@usegc S makeS() { return S(1); }
@usegc E makeE() { return E.x; }
@usegc C makeC() { return new C(); }

@usegc void useTypes() {
    makeS();
    makeE();
    makeC();
    cast(void) makeS();
    auto keep = makeS();
}
