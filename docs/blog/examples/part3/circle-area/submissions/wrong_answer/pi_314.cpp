// pi = 3.14 is off by about 5e-4 relative: too far for 1e-6.
#include <cstdio>
int main() { double r; std::scanf("%lf", &r); std::printf("%.10f\n", 3.14 * r * r); }
