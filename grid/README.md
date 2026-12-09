# Real-scene grid search

Run from the repository root with Python 3.11+, CMake, a C++20 compiler, and CUDA. The runner builds optimized Release binaries under `build/grid/`. The RTX 3080 Ti architecture (`86`) is the default. With CUDA 12.0 on the current machine, pass `--cuda-host-compiler /usr/bin/g++-12`; the CPU compiler defaults to `g++`.

```sh
python3 grid_search.py smoke --cuda-host-compiler /usr/bin/g++-12
python3 grid_search.py run --cuda-host-compiler /usr/bin/g++-12
```

`smoke` runs all 60 combinations once at 160 pixels wide and 1 sample per pixel, using the full real-scene geometry. `run` requires a passing smoke report for the same binaries and scene asset. It defaults to 2400 pixels wide, 768 samples per pixel, and five trials per configuration. `--width` and `--samples` override workload size; `--tolerance` sets the relative per-channel checksum tolerance (default 1%).

The grid crosses CPU/CUDA, float/double (for both BVH and rendering), SAH ratios 0.5/1/2/4/8, and leaf stop thresholds 1/3/6. Bin count stays at 16; CPU rendering uses 16 workers. The threshold stops splitting at or below that size, but SAH can also create larger leaves. Every trial starts a new process and builds a new BVH. Scenes and images are not reused across trials.

Results go into `benchmark-results/grid-smoke-*` or `benchmark-results/grid-run-*`. Each configuration has individual `trial-NN.json` files and a `summary.json`; the sweep also saves `summary.csv`, `rankings.json`, and a `manifest.json`. Use `--resume benchmark-results/grid-run-…` with the same mode and compiler settings to keep successful trials and retry incomplete or failed ones. Interrupted smoke runs can also be resumed with the `smoke` command.

Build time covers BVH construction only. CPU render time includes worker startup and traversal instrumentation; CUDA render time is the instrumented kernel measured by events. CUDA upload time includes host staging and device allocations, and readback is separate. Each trial saves tree statistics, traversal counts per bounce, and (CUDA only) stack usage and overflow counts. The linear RGB checksum is computed after rendering and compared to the first double/default trial on the same backend and workload. No PPMs are written. Only configurations with all trials passing are ranked.

After a full run, Nsight Compute captures the two fastest and two slowest valid CUDA configurations by median kernel time. The `.ncu-rep` files and exported details go in the corresponding configuration folders. Profiler timings are not included in the summaries. Hardware counter access is required; if you get `ERR_NVGPUCTRPERM`, ask the machine administrator to enable access or use `--no-nsight`. The application's traversal counters do not require Nsight permissions. You can resume a completed `--no-nsight` run without that flag to capture profiles later without repeating successful trials.
