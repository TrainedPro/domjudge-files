# @EXPECTED_RESULTS@: RUN-ERROR
# Builds a 512 MiB string (every byte written) with a 256 MiB limit:
# MemoryError or killed. DOMjudge has no memory verdict, so it is RUN-ERROR.
r = int(input())
big = "x" * (512 * 1024 * 1024)
print(len(big))
