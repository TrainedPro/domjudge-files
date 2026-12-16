# Scans right to left, so it usually prints a different pair than the C++ one.
import sys
data = sys.stdin.buffer.read().split()
n, t = int(data[0]), int(data[1])
a = list(map(int, data[2:2 + n]))
seen = {}
for k in range(n - 1, -1, -1):
    if t - a[k] in seen:
        print(k + 1, seen[t - a[k]])
        break
    seen.setdefault(a[k], k + 1)
