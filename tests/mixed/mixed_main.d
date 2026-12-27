import std.stdio;
import std.string : toStringz;

extern (C) int c_add(int a, int b);
extern (C) int c_square(int x);
extern (C) int cpp_len(const(char)* text);
extern (C++) int cpp_add_one(int x);
extern (C) int cpp_container_sum();

void main() {
    int sum = c_add(20, 22);
    int square = c_square(7);
    int len = cpp_len(toStringz("d++ works"));
    int plusOne = cpp_add_one(41);
    int containerSum = cpp_container_sum();

    writeln("sum=", sum, " square=", square, " len=", len,
            " plusOne=", plusOne, " container=", containerSum);
    assert(sum == 42);
    assert(square == 49);
    assert(len == 9);
    assert(plusOne == 42);
    assert(containerSum == 6);
    writeln("MIXED_ALL_OK");
}