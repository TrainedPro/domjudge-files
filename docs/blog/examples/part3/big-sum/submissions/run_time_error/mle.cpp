// @EXPECTED_RESULTS@: RUN-ERROR
#include <cstdio>
#include <vector>
int main() {
    std::vector<int> big(128u << 20, 1);   // 512 MiB
    std::printf("%d\n", big[1]);
}
