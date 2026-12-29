module inline_conflict_error;

@_Dlangplus_Inline_ @_Dlangplus_unInline_
int f(int x) { return x; }
