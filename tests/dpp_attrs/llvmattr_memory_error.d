module llvmattr_memory_error;

@__llvmattribute__("memory", "bogus")
int f() { return 1; }
