module llvmattr_unknown_error;

@__llvmattribute__("not_a_real_attr")
int f() { return 1; }
