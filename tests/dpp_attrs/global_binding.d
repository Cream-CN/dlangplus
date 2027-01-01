module global_binding;

int g = 1;

void setThroughLocalShadow() {
    int g = 5;
    _Global_ g = 9;
    _Global_;
}

void setFromTemplate(T)() {
    int g = 7;
    _Global_ g = 11;
}

void main() {
    setThroughLocalShadow();
    setFromTemplate!int();
}
