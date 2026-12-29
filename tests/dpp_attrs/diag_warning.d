module diag_warning;

[[nodiscard]]
int nd() { return 1; }

@_Dlangplus_noDiscard_("reason")
int nd2() { return 2; }

void main() {
    nd();
    nd2();
    cast(void) nd();
}
