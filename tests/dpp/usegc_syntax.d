module dpp_usegc_syntax;

@usegc void functionAttribute() {}

void statementBlock()
{
    @usegc { int x = 1; }
    @usegc(region) { int x = 2; }
    @usegc(generational) { int x = 3; }
    @usegc(incremental) { int x = 4; }
    @usegc(default) { int x = 5; }
    @usegc(none) { int x = 6; }
}

@usegc
{
    void groupedAttribute() {}
}

@usegc(region) void variantAttribute() {}

void legacyDeclarationContext()
{
    @safe int x = 1;
}