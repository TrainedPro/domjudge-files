// Output validator for "Any Pair", written against the raw interface
// (no validate.h needed):
//   argv[1] = test input, argv[2] = jury answer, argv[3] = feedback dir
//   team output on stdin
//   exit 42 = accepted, exit 43 = wrong answer, anything else = judge error
#include <cstdio>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>
using namespace std;

static string feedback_dir;

static void verdict(int code, const string &msg) {
    ofstream(feedback_dir + "/judgemessage.txt") << msg << "\n";
    exit(code);
}

int main(int argc, char **argv) {
    if (argc < 4) { cerr << "usage: validate input answer feedback_dir\n"; return 1; }
    feedback_dir = argv[3];

    ifstream in(argv[1]);
    long long n, t;
    if (!(in >> n >> t)) { cerr << "bad input file\n"; return 1; }
    vector<long long> a(n + 1);
    for (long long k = 1; k <= n; k++) in >> a[k];

    long long i, j;
    if (!(cin >> i >> j)) verdict(43, "expected two integers");
    if (i < 1 || i > n || j < 1 || j > n) verdict(43, "position out of range");
    if (i == j) verdict(43, "positions must be different");
    if (a[i] + a[j] != t)
        verdict(43, "a[" + to_string(i) + "] + a[" + to_string(j) + "] = " +
                        to_string(a[i] + a[j]) + ", not " + to_string(t));
    string extra;
    if (cin >> extra) verdict(43, "trailing output: " + extra);
    verdict(42, "ok");
}
