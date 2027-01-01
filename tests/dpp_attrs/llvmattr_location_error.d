module llvmattr_location_error;

void f(@__llvmattribute__("nounwind") int* p) {}
