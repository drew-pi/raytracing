#include <color.h>
#include <cuda_check.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>
#include <sstream>

namespace {

constexpr int test_count = 8;

__global__ void test_color(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  switch (i) {
  case 0:
    results[i] = linear_to_gamma(0.25f) == 0.5f;
    break;
  case 1:
    results[i] =
        linear_to_gamma(-1.0f) == 0.0f && linear_to_gamma(0.0f) == 0.0f;
    break;
  case 2:
    results[i] = linear_to_gamma(0.25) == 0.5;
    break;
  case 3: {
    const Color<float> color(0.25f, 0.0f, 1.0f);
    const auto rgb = to_rgb8(color);
    results[i] = rgb.r == 128 && rgb.g == 0 && rgb.b == 255;
    break;
  }
  case 4: {
    const auto rgb = to_rgb8(Color<float>(-1.0f, 2.0f, 0.25f));
    results[i] = rgb.r == 0 && rgb.g == 255 && rgb.b == 128;
    break;
  }
  case 5: {
    const auto rgb = to_rgb8(Color<double>(0.0, 0.25, 1.0));
    results[i] = rgb.r == 0 && rgb.g == 128 && rgb.b == 255;
    break;
  }
  case 6: {
    const Color<float> color(1.0f, 0.25f, 0.0f);
    results[i] = color.x() == 1.0f && color.y() == 0.25f && color.z() == 0.0f;
    break;
  }
  case 7: {
    const auto rgb = to_rgb8(Color<float>(0.0f, 0.0f, 0.0f));
    results[i] = rgb.r == 0 && rgb.g == 0 && rgb.b == 0;
    break;
  }
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  test_color<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "color test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));

  std::ostringstream out;
  write_color(out, Color<float>(0.25f, 0.0f, 1.0f));
  const bool host_passed = out.str() == "128 0 255\n";
  if (!host_passed)
    std::cerr << "color host output test failed\n";

  std::cout << "color GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count && host_passed ? EXIT_SUCCESS : EXIT_FAILURE;
}
