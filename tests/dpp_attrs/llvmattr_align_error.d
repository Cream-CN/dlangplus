module llvmattr_align_error;

void f(@__llvmattribute__("align", 3) int* p) {}
