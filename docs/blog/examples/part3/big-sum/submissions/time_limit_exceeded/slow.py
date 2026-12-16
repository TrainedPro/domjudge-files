# Re-sums the prefix for every element: O(n^2), fine for small, too slow for large.
import sys
data = sys.stdin.read().split()
a = list(map(int, data[1:]))
s = 0
for i in range(len(a)):
    s = sum(a[: i + 1])
print(s)
