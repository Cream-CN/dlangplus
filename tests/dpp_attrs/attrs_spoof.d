module attrs_spoof;

@("__dlangplus_attr__:inline")
int notInlined(int x) { return x; }

@("__dlangplus_attr_v2__:")
int malformedMarker(int x) { return x; }

@_Dlangplus_noDiscard_("reason with \x1f separator")
int nd() { return 1; }

void main() { nd(); }
