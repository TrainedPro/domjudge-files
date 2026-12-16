#!/usr/bin/env python3
"""Exit code 42 = valid input, 43 = invalid input."""
import re
import sys

N = 200_000                    # copied from the statement
V = 10**9                      # copied from the statement
INTEGER = re.compile(r"0|-?[1-9][0-9]*")


def check(ok, message):
    if not ok:
        print(message)
        sys.exit(43)


def integers(line):
    parts = line.split(" ")    # exactly one space, so "1  2" fails
    for part in parts:
        check(INTEGER.fullmatch(part), f"not a clean integer: {part!r}")
    return [int(part) for part in parts]


text = sys.stdin.buffer.read().decode("ascii", errors="replace")
lines = text.split("\n")
check(len(lines) == 3 and lines[2] == "", "expected exactly two lines")

first = integers(lines[0])
check(len(first) == 2, "line 1 must hold exactly n and k")
n, k = first
check(1 <= n <= N, f"n out of range: {n}")
check(1 <= k <= n, f"k out of range: {k}")

a = integers(lines[1])
check(len(a) == n, f"expected {n} scores, found {len(a)}")
for i, value in enumerate(a, 1):
    check(-V <= value <= V, f"a_{i} out of range: {value}")

sys.exit(42)
