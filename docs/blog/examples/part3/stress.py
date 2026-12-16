import random, subprocess, sys
fast, slow = sys.argv[1], sys.argv[2]
random.seed(9160)
for i in range(1, 1001):
    n = random.randint(1, 8)
    k = random.randint(1, n)
    a = [random.randint(-5, 5) for _ in range(n)]
    text = f"{n} {k}\n{' '.join(map(str, a))}\n"
    x = subprocess.run([fast], input=text, capture_output=True, text=True).stdout
    y = subprocess.run([slow], input=text, capture_output=True, text=True).stdout
    if x != y:
        print(f"Different answers on test {i}:\n{text}{fast}: {x}{slow}: {y}")
        sys.exit(1)
print("1000 small tests, all answers equal")
