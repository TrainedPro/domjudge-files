// Fails only because of case_sensitive: the default checker would accept it.
#include <iostream>
#include <string>
using namespace std;
int main() { string s; cin >> s; cout << "hello " << s << "!" << endl; }
