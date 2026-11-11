#!/usr/bin/env bash
# Configure and build LLVM (Release + assertions) with clang and mlir.
# Usage: ./build.sh [path-to-llvm-project]
set -euo pipefail

LLVM_SRC="${1:-$HOME/work/llvm-project}"
BUILD_DIR="$LLVM_SRC/build"
COMPILE_JOBS="${COMPILE_JOBS:-24}"
LINK_JOBS="${LINK_JOBS:-4}"

cmake -S "$LLVM_SRC/llvm" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DLLVM_ENABLE_ASSERTIONS=ON \
  -DLLVM_ENABLE_PROJECTS="clang;mlir" \
  -DLLVM_TARGETS_TO_BUILD="X86;NVPTX" \
  -DCMAKE_C_COMPILER=clang \
  -DCMAKE_CXX_COMPILER=clang++ \
  -DLLVM_USE_LINKER=lld \
  -DLLVM_PARALLEL_COMPILE_JOBS="$COMPILE_JOBS" \
  -DLLVM_PARALLEL_LINK_JOBS="$LINK_JOBS" \
  -DLLVM_CCACHE_BUILD=ON

time ninja -C "$BUILD_DIR"

echo "Done. Add to PATH: export PATH=$BUILD_DIR/bin:\$PATH"