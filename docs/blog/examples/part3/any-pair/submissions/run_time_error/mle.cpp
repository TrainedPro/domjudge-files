// @EXPECTED_RESULTS@: RUN-ERROR
#include <cstdio>
#include <vector>
int main() {
    std::vector<long long> big(64u << 20, 7);   // 512 MiB
    std::printf("%lld\n", big[99]);
}
