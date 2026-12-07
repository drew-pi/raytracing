#include <cuda_check.h>
#include <interval.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>
#include <limits>
#include <numeric>

namespace {

constexpr int test_count = 16;

__global__ void test_interval(bool *results, float largest,
                              float expected_extreme_mid) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  const Interval<float> interval(0.0f, 1.0f);
  switch (i) {
  case 0:
    results[i] = interval.contains(0.0f);
    break;
  case 1:
    results[i] = interval.contains(1.0f);
    break;
  case 2:
    results[i] = !interval.surrounds(0.0f);
    break;
  case 3:
    results[i] = interval.surrounds(0.5f);
    break;
  case 4:
    results[i] = interval.clamp(-0.25f) == 0.0f;
    break;
  case 5:
    results[i] = interval.clamp(1.5f) == 1.0f;
    break;
  case 6: {
    const auto expanded = interval.expand(2.0f);
    results[i] = expanded.min() == -1.0f && expanded.max() == 2.0f;
    break;
  }
  case 7:
    results[i] = Interval<float>().is_empty();
    break;
  case 8: {
    const Interval<float> combined(Interval<float>(-2.0f, 0.0f), interval);
    results[i] = combined.min() == -2.0f && combined.max() == 1.0f;
    break;
  }
  case 9: {
    const Interval<float> combined(interval, Interval<float>(2.0f, 3.0f));
    results[i] = combined.min() == 0.0f && combined.max() == 3.0f;
    break;
  }
  case 10:
    results[i] = Interval<float>(2.0f, 6.0f).mid() == 4.0f;
    break;
  case 11:
    results[i] = Interval<float>(-largest, largest).mid() == 0.0f;
    break;
  case 12:
    results[i] =
        Interval<float>(largest / 2.0f, largest).mid() == expected_extreme_mid;
    break;
  case 13:
    results[i] = Interval<float>::standard().min() == 0.001f &&
                 Interval<float>::standard().contains(largest);
    break;
  case 14:
    results[i] = Interval<float>::universe().contains(-largest) &&
                 Interval<float>::universe().contains(largest);
    break;
  case 15:
    results[i] = interval.size() == 1.0f && Interval<float>::empty().is_empty();
    break;
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  const float largest = std::numeric_limits<float>::max();
  const float expected_extreme_mid = std::midpoint(largest / 2.0f, largest);
  test_interval<<<1, test_count>>>(results, largest, expected_extreme_mid);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i]) {
      ++passed;
    } else {
      std::cerr << "Interval test " << i << " failed\n";
    }
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "Interval GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
