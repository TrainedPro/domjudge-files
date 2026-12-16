#!/usr/bin/env python3
"""Writes every secret .in file. Run it from the problem folder."""
import random
from pathlib import Path

random.seed(9160)              # fixed, so every run gives the same files

N = 200_000                    # copied from the statement
V = 10**9                      # copied from the statement
OUT = Path("data/secret")
OUT.mkdir(parents=True, exist_ok=True)


def write(name, k, a):
    text = f"{len(a)} {k}\n{' '.join(map(str, a))}\n"
    (OUT / f"{name}.in").write_text(text)


def rnd(n, low=-V, high=V):
    return [random.randint(low, high) for _ in range(n)]


write("01-min", 1, [0])                                  # smallest input
write("02-k-equals-n", 5, [3, -4, 5, -6, 7])             # only one block exists
write("03-all-negative", 2, [-5, -3, -8, -2])            # catches best = 0
write("04-best-is-first", 3, [9, 9, 9, 1, 1, 1, 1])      # catches a skipped first block
write("05-best-is-last", 3, [1, 1, 1, 1, 9, 9, 9])       # catches a skipped last block
write("06-small-random", 4, rnd(10, -20, 20))            # can be checked by hand
write("07-max-sum", N, [V] * N)                          # biggest answer, catches int
write("08-min-sum", N, [-V] * N)                         # smallest answer
write("09-max-n-half-k", N // 2, rnd(N))                 # slowest case for n * k
write("10-max-n-k-one", 1, rnd(N))                       # most blocks possible
