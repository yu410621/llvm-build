# llvm-build

Build script and study notes for a from-source LLVM toolchain.

## Environment

| Item | Value |
| --- | --- |
| CPU | Intel Core i9-14900K (24 cores / 32 threads) |
| Memory | 48 GB DDR5 |
| OS | Ubuntu 24.04 LTS |
| Host compiler | Ubuntu clang 18.1.3, linked with lld |
| LLVM version | 23.1.5 (tag `llvmorg-23.1.5`, commit `392dfff97d29`) |

## Build

```bash
git clone https://github.com/llvm/llvm-project.git ~/work/llvm-project
cd ~/work/llvm-project && git switch -c study-23.1.5 llvmorg-23.1.5
./build.sh ~/work/llvm-project
export PATH=$HOME/work/llvm-project/build/bin:$PATH
```

## Why these CMake options

| Option | Reason |
| --- | --- |
| `CMAKE_BUILD_TYPE=Release` + `LLVM_ENABLE_ASSERTIONS=ON` | Much smaller and faster than a Debug build, while assertions still catch most misuse of LLVM APIs and enable `-debug` output. |
| `LLVM_ENABLE_PROJECTS="clang;mlir"` | clang is needed to emit IR from C; mlir is needed for later MLIR work. |
| `LLVM_TARGETS_TO_BUILD="X86;NVPTX"` | Only the host target and the NVIDIA GPU target. Cuts build time and disk usage. |
| `LLVM_USE_LINKER=lld` | Faster and uses less memory than GNU ld. |
| `LLVM_PARALLEL_COMPILE_JOBS=24` | Some clang sources need several GB each; 32 jobs may run out of 48 GB. |
| `LLVM_PARALLEL_LINK_JOBS=4` | Linking uses far more memory than compiling. |
| `LLVM_CCACHE_BUILD=ON` | Makes rebuilds fast. |

## Results

| Step | Wall time | Notes |
| --- | --- | --- |
| `ninja -C build` | 11m37s | 7218 targets, 265 CPU-minutes |
| `ninja -C build check-llvm` | 2m11s | 75991 tests: 40060 passed, 0 failed, 65 expected failures, 35456 unsupported |

Build directory size: **TODO** (`du -sh build`)

About 47% of the tests are reported as unsupported. This is expected:
they belong to targets that are not built here (AArch64, RISC-V, etc.).

## Layout

- `build.sh`: configure and build LLVM
- `notes/`: study notes
- `ir-lab/`: hand-written LLVM IR exercises