// @EXPECTED_RESULTS@: RUN-ERROR
// Touches 512 MiB with a 256 MiB limit. DOMjudge has no memory verdict:
// running out of memory ends as RUN-ERROR.
#include <cstdio>
#include <vector>
int main() {
    std::vector<char> big(512u << 20, 1);
    std::printf("%d\n", (int)big[12345]);
}
