#include <cuda_check.h>
#include <triangle.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 11;

__global__ void test_triangle(const point3<float> *vertices, bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  const auto a = vertices[0];
  const auto b = vertices[1];
  const auto c = vertices[2];
  const Interval<float> range(0.001f, 100.0f);
  TriangleIntersectionRecord<float> out{};
  switch (i) {
  case 0: {
    const Ray<float> ray(V(0.25f, 0.25f, 2.0f), V(0.0f, 0.0f, -1.0f));
    results[i] = intersect_triangle(ray, range, a, b, c, out) &&
                 out.t == 2.0f && out.u == 0.25f && out.v == 0.25f;
    break;
  }
  case 1: {
    const Ray<float> ray(V(0.0f, 0.0f, 2.0f), V(0.0f, 0.0f, -1.0f));
    results[i] = intersect_triangle(ray, range, a, b, c, out) &&
                 out.u == 0.0f && out.v == 0.0f;
    break;
  }
  case 2: {
    const Ray<float> ray(V(0.75f, 0.75f, 2.0f), V(0.0f, 0.0f, -1.0f));
    results[i] = !intersect_triangle(ray, range, a, b, c, out);
    break;
  }
  case 3: {
    const Ray<float> ray(V(0.25f, 0.25f, 2.0f), V(1.0f, 0.0f, 0.0f));
    results[i] = !intersect_triangle(ray, range, a, b, c, out);
    break;
  }
  case 4: {
    const Ray<float> ray(V(0.25f, 0.25f, 2.0f), V(0.0f, 0.0f, 1.0f));
    results[i] = !intersect_triangle(ray, range, a, b, c, out);
    break;
  }
  case 5: {
    const Ray<float> ray(V(0.25f, 0.25f, -2.0f), V(0.0f, 0.0f, 1.0f));
    results[i] = intersect_triangle(ray, range, a, b, c, out) && out.t == 2.0f;
    break;
  }
  case 6: {
    const Ray<float> ray(V(0.25f, 0.25f, 2.0f), V(0.0f, 0.0f, -1.0f));
    results[i] =
        !intersect_triangle(ray, Interval<float>(2.0f, 3.0f), a, b, c, out) &&
        !intersect_triangle(ray, Interval<float>(1.0f, 2.0f), a, b, c, out);
    break;
  }
  case 7: {
    const auto box = triangle_bounding_box(a, b, c);
    results[i] = box.x_axis().min() == 0.0f && box.y_axis().max() == 1.0f &&
                 box.z_axis().size() > 0.0f;
    break;
  }
  case 8: {
    const auto box = triangle_bounding_box(TriangleIndices{0, 1, 2}, vertices);
    results[i] = box.x_axis().max() == 1.0f && box.z_axis().size() > 0.0f;
    break;
  }
  case 9: {
    const auto center = triangle_centroid(a, b, c);
    results[i] = fabsf(center.x() - 1.0f / 3.0f) < 1e-6f &&
                 fabsf(center.y() - 1.0f / 3.0f) < 1e-6f;
    break;
  }
  case 10: {
    const auto center = triangle_centroid(TriangleIndices{0, 1, 2}, vertices);
    results[i] = fabsf(center.x() - 1.0f / 3.0f) < 1e-6f &&
                 fabsf(center.y() - 1.0f / 3.0f) < 1e-6f;
    break;
  }
  }
}

} // namespace

int main() {
  point3<float> *vertices = nullptr;
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&vertices, 3 * sizeof(point3<float>)));
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));
  vertices[0] = {0.0f, 0.0f, 0.0f};
  vertices[1] = {1.0f, 0.0f, 0.0f};
  vertices[2] = {0.0f, 1.0f, 0.0f};

  test_triangle<<<1, test_count>>>(vertices, results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "triangle test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  CUDA_CHECK(cudaFree(vertices));
  std::cout << "triangle GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
