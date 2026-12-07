#!/bin/sh
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
OUTPUT_DIR="$REPO_ROOT/build/cuda/tests"
NVCC=${NVCC:-nvcc}
CUDA_ARCH=${CUDA_ARCH:-sm_86}
mkdir -p "$OUTPUT_DIR"

for source in "$REPO_ROOT"/cuda/tests/test_*.cu; do
    name=$(basename "$source" .cu)
    echo "Building $name"
    "$NVCC" -std=c++20 -arch="$CUDA_ARCH" -I"$REPO_ROOT/cuda/include" \
        "$source" -o "$OUTPUT_DIR/$name"
    "$OUTPUT_DIR/$name"
done
