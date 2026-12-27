#include "helper.hpp"

#include <string>
#include <vector>

extern "C" int cpp_len(const char *text) {
    std::string s(text);
    // std::string usage proves the C++ standard library is linked in.
    return static_cast<int>(s.size());
}

int cpp_add_one(int x) { return x + 1; }

extern "C" int cpp_container_sum() {
    std::vector<int> values = {1, 2, 3};
    int total = 0;
    for (int v : values) total += v;
    return total;
}