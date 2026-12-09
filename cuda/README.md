# Launch Codes

**Run these commands from `raytracer/`, the repository root—not its parent or the `cuda/` subdirectory.**

My personal RTX 3080 Ti uses CUDA architecture `86`. With no arguments, the executable renders a 320×240, 4-sample preview to `real_scene_gpu.ppm` in the current directory; `--full` uses 2400×1800 and 768 samples.

## Debug

Use this build while developing and checking CUDA kernel correctness.

### Configure

```sh
cmake -S cuda -B build/cuda/debug \
  -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_CUDA_ARCHITECTURES=86
```

### Build

```sh
cmake --build build/cuda/debug --parallel
```

### Run

```sh
./build/cuda/debug/raytracer_cuda
```

After changing CUDA source files, rebuild and run:

```sh
cmake --build build/cuda/debug --parallel
./build/cuda/debug/raytracer_cuda
```

Configuring generates `build/cuda/debug/compile_commands.json` for clangd. Standalone tests are built outside the application target and are not in this database.

Run the standalone GPU tests from the repository root with `./cuda/tests/run_tests.sh`.

Debug builds are for correctness work, not performance comparisons. Use the Profile or Release build for timing and Nsight measurements.

## Release

The release profile builds an optimized version of the CUDA ray tracer.

### Configure

```sh
cmake -S cuda -B build/cuda/release \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CUDA_ARCHITECTURES=86 \
  '-DCMAKE_CUDA_FLAGS_RELEASE=-O3 -DNDEBUG' \
  '-DCMAKE_CXX_FLAGS_RELEASE=-O3 -DNDEBUG -march=native -fno-math-errno -fno-trapping-math'
```

### Build

```sh
cmake --build build/cuda/release --parallel
```

### Run

```sh
./build/cuda/release/raytracer_cuda
```

After changing CUDA source files, only rebuild and run:

```sh
cmake --build build/cuda/release --parallel
./build/cuda/release/raytracer_cuda
```

## Profile

The profile build is optimized while retaining debugging information for profiling.

### Configure

```sh
cmake -S cuda -B build/cuda/profile \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DCMAKE_CUDA_ARCHITECTURES=86
```

### Build

```sh
cmake --build build/cuda/profile --parallel
```

### Run

```sh
./build/cuda/profile/raytracer_cuda
```

After changing CUDA source files, only rebuild and run:

```sh
cmake --build build/cuda/profile --parallel
./build/cuda/profile/raytracer_cuda
```

### Run with NVIDIA Nsight Systems

Remove previous reports and profile the default preview (append `--full` after the executable for the full scene settings):

```sh
rm -f build/cuda/profile/report.nsys-rep
rm -f build/cuda/profile/report.sqlite

nsys profile \
  --force-overwrite=true \
  --output=build/cuda/profile/report \
  ./build/cuda/profile/raytracer_cuda
```

### View the Terminal Summary

```sh
nsys stats build/cuda/profile/report.nsys-rep
```

### Generate the Markdown Report

```sh
./cuda/generate_report.sh first-gpu-run
```

# CUDA Ray Tracer

## Directory Structure

```text
cuda/
├── CMakeLists.txt
├── README.md
├── generate_report.sh
├── include/       # GPU headers
├── tests/         # Standalone GPU tests and run_tests.sh
└── src/
    ├── host_include/  # CPU-only BVH/material builder headers
    ├── scenes/        # CPU scene bridge
    ├── gpu_scene.h / gpu_scene.cu  # Upload and GPU buffers
    ├── render.h / render.cu        # Rendering kernel and launch
    └── main.cu        # CLI and image output
```
