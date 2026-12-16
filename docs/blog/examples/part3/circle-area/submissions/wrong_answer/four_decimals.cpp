// 4 decimals: fine for r = 1000 (relative error tiny), wrong for r = 1
// (3.1416 vs 3.14159265: both errors above 1e-6).
#include <cmath>
#include <cstdio>
int main() { double r; std::scanf("%lf", &r); std::printf("%.4f\n", M_PI * r * r); }
