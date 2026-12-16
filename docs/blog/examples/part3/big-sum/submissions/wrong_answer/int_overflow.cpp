// 32-bit int: passes every small test, overflows on the large group.
#include <cstdio>
int main() {
    int n; std::scanf("%d", &n);
    int s = 0;
    for (int i = 0; i < n; i++) { int x; std::scanf("%d", &x); s += x; }
    std::printf("%d\n", s);
}
