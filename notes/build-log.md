# 构建记录

## 2026-11-11 首次构建 LLVM 23.1.5

- 耗时：构建 11m37s，check-llvm 2m11s。
- 观察：check-llvm 有 46.66% 的测试是 Unsupported。
  原因是只构建了 X86 和 NVPTX 两个后端，其他后端的测试自动跳过。
- 观察：user 时间 265 分钟，real 时间 11.6 分钟，并行效率约 23 倍，
  和 LLVM_PARALLEL_COMPILE_JOBS=24 吻合。