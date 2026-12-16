import sys
data = sys.stdin.read().split()
a = list(map(int, data[1:]))
def total(i):
    return 0 if i == len(a) else a[i] + total(i + 1)
print(total(0))
