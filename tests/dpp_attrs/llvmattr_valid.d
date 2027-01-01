module llvmattr_valid;

@__llvmattribute__("nounwind")
@__llvmattribute__("memory", "none")
@__llvmattribute__("target-cpu", "skylake")
int ok(int* p) { return *p; }

void withPtr(@__llvmattribute__("align", 16)
             @__llvmattribute__("nonnull") int* p) {}
