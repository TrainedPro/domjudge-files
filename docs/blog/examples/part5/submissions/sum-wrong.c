/* Wrong answer on purpose: assumes the numbers are never negative. */
#include <stdio.h>
#include <stdlib.h>
int main(void) {
    int a, b;
    scanf("%d %d", &a, &b);
    printf("%d\n", abs(a) + abs(b));
    return 0;
}
