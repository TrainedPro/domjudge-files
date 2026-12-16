import sys
data = sys.stdin.read().split()
a = list(map(int, data[2:]))
print(a[len(a) + 1])
