// Tries every pair, O(n^2): far too slow for n = 200000.
#include <cstdio>
#include <vector>
int main() {
    int n; long long t;
    std::scanf("%d %lld", &n, &t);
    std::vector<long long> a(n);
    for (auto &x : a) std::scanf("%lld", &x);
    int bi = -1, bj = -1;
    for (int i = 0; i < n; i++)
        for (int j = i + 1; j < n; j++)
            if (a[i] + a[j] == t) { bi = i; bj = j; }
    std::printf("%d %d\n", bi + 1, bj + 1);
}
