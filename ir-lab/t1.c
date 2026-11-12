int add(int a, int b) { return a + b; }
int max(int a, int b) { return a > b ? a : b; }
int sum(int n) {
  int s = 0;
  for (int i = 1; i <= n; i++) s += i;
  return s;
}