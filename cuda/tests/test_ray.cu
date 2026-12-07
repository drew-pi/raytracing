#include <cuda_check.h>
#include <ray.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 8;

__global__ void test_ray(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  const point3<float> origin(1.0f, 2.0f, 3.0f);
  const vec3<float> direction(2.0f, -4.0f, 0.0f);
  const Ray<float> ray(origin, direction, 0.75f);
  switch (i) {
  case 0: {
    const Ray<float> empty;
    results[i] = empty.origin().x() == 0.0f && empty.direction().y() == 0.0f &&
                 empty.time() == 0.0f;
    break;
  }
  case 1:
    results[i] = ray.origin().x() == 1.0f && ray.origin().y() == 2.0f &&
                 ray.origin().z() == 3.0f;
    break;
  case 2:
    results[i] = ray.direction().x() == 2.0f && ray.direction().y() == -4.0f &&
                 ray.direction().z() == 0.0f;
    break;
  case 3:
    results[i] =
        ray.time() == 0.75f && Ray<float>(origin, direction).time() == 0.0f;
    break;
  case 4: {
    const auto point = ray.at(2.0f);
    results[i] = point.x() == 5.0f && point.y() == -6.0f && point.z() == 3.0f;
    break;
  }
  case 5: {
    const auto inverted = ray.invert_direction();
    results[i] =
        inverted.x() == 0.5f && inverted.y() == -0.25f && inverted.z() == 0.0f;
    break;
  }
  case 6: {
    const Ray<float> stationary(origin);
    results[i] = stationary.at(100.0f).x() == origin.x() &&
                 stationary.direction().z() == 0.0f &&
                 stationary.time() == 0.0f;
    break;
  }
  case 7: {
    const Ray<double> double_ray(point3<double>(-3.0, 0.0, 5.0),
                                 vec3<double>(4.0, 0.0, -2.0), 1.5);
    const auto point = double_ray.at(0.5);
    const auto inverted = double_ray.invert_direction();
    results[i] = point.x() == -1.0 && point.z() == 4.0 &&
                 inverted.x() == 0.25 && inverted.y() == 0.0 &&
                 inverted.z() == -0.5 && double_ray.time() == 1.5;
    break;
  }
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  test_ray<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "ray test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "ray GPU tests: " << passed << '/' << test_count << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
