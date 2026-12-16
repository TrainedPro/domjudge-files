# Correct answer, but burns 1.5 seconds of CPU time first.
# With the 1 second limit of sum-two this is TIMELIMIT; with 3 seconds it passes.
import time
start = time.process_time()
while time.process_time() - start < 1.5:
    pass
a, b = map(int, input().split())
print(a + b)
