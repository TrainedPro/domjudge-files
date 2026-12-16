n, k = map(int, input().split())
a = list(map(int, input().split()))

prefix = [0]
for x in a:
    prefix.append(prefix[-1] + x)
print(max(prefix[i + k] - prefix[i] for i in range(max(1, n - k))))
