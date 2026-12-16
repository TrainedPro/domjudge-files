// Hash map: prints the first pair found scanning left to right.
#include <cstdio>
#include <unordered_map>
int main() {
    int n; long long t;
    std::scanf("%d %lld", &n, &t);
    std::unordered_map<long long, int> seen;
    seen.reserve(n * 2);
    for (int k = 1; k <= n; k++) {
        long long x; std::scanf("%lld", &x);
        auto it = seen.find(t - x);
        if (it != seen.end()) { std::printf("%d %d\n", it->second, k); return 0; }
        seen.emplace(x, k);
    }
}
