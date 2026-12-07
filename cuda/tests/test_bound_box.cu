#include <bound_box.h>
#include <cuda_check.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 13;

__global__ void test_bound_box(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  const BoundingBox<float> box(V(0.0f, 0.0f, 0.0f), V(2.0f, 4.0f, 6.0f));
  const Interval<float> range(0.0f, 100.0f);
  switch (i) {
  case 0: {
    const BoundingBox<float> empty;
    results[i] = empty.x_axis().is_empty() && empty.y_axis().is_empty() &&
                 empty.z_axis().is_empty();
    break;
  }
  case 1: {
    const BoundingBox<float> from_axes(Interval<float>(0.0f, 2.0f),
                                       Interval<float>(0.0f, 4.0f),
                                       Interval<float>(0.0f, 6.0f));
    results[i] = from_axes.x_axis().max() == 2.0f &&
                 from_axes.y_axis().max() == 4.0f &&
                 from_axes.z_axis().max() == 6.0f;
    break;
  }
  case 2:
    results[i] = box.get_axis(0).size() == 2.0f && box.minimum(1) == 0.0f &&
                 box.maximum(2) == 6.0f && box.extent(0) == 2.0f;
    break;
  case 3:
    results[i] = box.centroid().x() == 1.0f && box.centroid().y() == 2.0f &&
                 box.centroid().z() == 3.0f && box.surface_area() == 88.0f &&
                 box.longest_axis() == 2;
    break;
  case 4: {
    const BoundingBox<float> reversed(V(2.0f, 4.0f, 6.0f), V(0.0f, 0.0f, 0.0f));
    results[i] =
        reversed.x_axis().min() == 0.0f && reversed.y_axis().max() == 4.0f;
    break;
  }
  case 5: {
    const BoundingBox<float> triangle(V(0.0f, 0.0f, 1.0f), V(2.0f, 4.0f, 1.0f),
                                      V(1.0f, 3.0f, 1.0f));
    results[i] = triangle.x_axis().min() == 0.0f &&
                 triangle.y_axis().max() == 4.0f &&
                 triangle.z_axis().size() > 0.0f;
    break;
  }
  case 6: {
    const BoundingBox<float> other(V(-1.0f, -2.0f, -3.0f), V(1.0f, 2.0f, 3.0f));
    const BoundingBox<float> combined(box, other);
    results[i] = combined.x_axis().min() == -1.0f &&
                 combined.y_axis().max() == 4.0f &&
                 combined.z_axis().min() == -3.0f;
    break;
  }
  case 7: {
    const BoundingBox<float> extended(box, V(-1.0f, 3.0f, 7.0f));
    const BoundingBox<float> extended_reverse(V(-1.0f, 3.0f, 7.0f), box);
    results[i] = extended.x_axis().min() == -1.0f &&
                 extended.z_axis().max() == 7.0f &&
                 extended_reverse.z_axis().max() == 7.0f;
    break;
  }
  case 8: {
    const Ray<float> ray(V(-2.0f, 2.0f, 3.0f), V(1.0f, 0.0f, 0.0f));
    results[i] = box.hit(ray, range, ray.invert_direction());
    break;
  }
  case 9: {
    const Ray<float> ray(V(-2.0f, 5.0f, 3.0f), V(1.0f, 0.0f, 0.0f));
    results[i] = !box.hit(ray, range, ray.invert_direction());
    break;
  }
  case 10: {
    const Ray<float> ray(V(-2.0f, 2.0f, 3.0f), V(-1.0f, 0.0f, 0.0f));
    results[i] = !box.hit(ray, range, ray.invert_direction());
    break;
  }
  case 11: {
    const Ray<float> ray(V(-2.0f, 2.0f, 3.0f), V(1.0f, 0.0f, 0.0f));
    results[i] =
        !box.hit(ray, Interval<float>(0.0f, 1.0f), ray.invert_direction()) &&
        box.hit(ray, Interval<float>(2.0f, 2.0f), ray.invert_direction());
    break;
  }
  case 12:
    results[i] = BoundingBox<float>::empty().x_axis().is_empty() &&
                 BoundingBox<float>::universe().x_axis().contains(0.0f);
    break;
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));
  test_bound_box<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "bound_box test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "bound_box GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
