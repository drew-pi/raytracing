#include <cuda_check.h>
#include <utility.h>

#include <cuda_runtime.h>

#include <cmath>
#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 8;

__global__ void test_utility(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  rng::State state(42, static_cast<std::uint64_t>(i));
  switch (i) {
  case 0:
    results[i] = fabsf(degree_to_radians(180.0f) - 3.14159265f) < 1e-6f;
    break;
  case 1: {
    rng::State first(42, 0);
    rng::State second(42, 0);
    bool same = true;
    for (int draw = 0; draw < 128; ++draw)
      same &= random_real<float>(first) == random_real<float>(second);
    results[i] = same;
    break;
  }
  case 2: {
    rng::State first(42, 0);
    rng::State second(42, 1);
    bool different = false;
    for (int draw = 0; draw < 16; ++draw)
      different |= random_real<float>(first) != random_real<float>(second);
    results[i] = different;
    break;
  }
  case 3:
    results[i] = fabs(degree_to_radians(90.0) - 1.5707963267948966) < 1e-14;
    break;
  case 4: {
    bool in_range = true;
    for (int draw = 0; draw < 1024; ++draw) {
      const float value = random_real<float>(state);
      in_range &= value > 0.0f && value <= 1.0f;
    }
    results[i] = in_range;
    break;
  }
  case 5: {
    bool in_range = true;
    for (int draw = 0; draw < 1024; ++draw) {
      const double value = random_real(-1.0, 2.0, state);
      const int integer = random_int(-3, 7, state);
      in_range &= value >= -1.0 && value <= 2.0;
      in_range &= integer >= -3 && integer <= 7;
    }
    results[i] = in_range;
    break;
  }
  case 6: {
    rng::State untouched(42, 6);
    results[i] = random_real(3.0f, 3.0f, state) == 3.0f &&
                 random_real<float>(state) == random_real<float>(untouched);
    break;
  }
  case 7:
    results[i] = random_int(-9, -9, state) == -9;
    break;
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  test_utility<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i]) {
      ++passed;
    } else {
      std::cerr << "Utility test " << i << " failed\n";
    }
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "Utility GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
