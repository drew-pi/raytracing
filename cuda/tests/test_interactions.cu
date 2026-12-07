#include <cuda_check.h>
#include <interactions.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 5;

__global__ void test_interactions(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  switch (i) {
  case 0: {
    const SurfaceInteraction<float> hit{
        {1.0f, 2.0f, 3.0f}, 4.0f, {0.0f, 0.0f, 1.0f},
        {0.0f, 1.0f, 0.0f}, 7,    true};
    results[i] = hit.p.x() == 1.0f && hit.t == 4.0f &&
                 hit.geometric_normal.z() == 1.0f &&
                 hit.shading_normal.y() == 1.0f && hit.material_id == 7 &&
                 hit.front_face;
    break;
  }
  case 1: {
    SurfaceInteraction<float> hit{};
    hit.material_id = 12;
    hit.front_face = false;
    results[i] = hit.material_id == 12 && !hit.front_face;
    break;
  }
  case 2: {
    const BVHHit<float> hit{42, 0.5f, 0.25f, 0.75f};
    results[i] = hit.triangle_id == 42 && hit.t == 0.5f && hit.u == 0.25f &&
                 hit.v == 0.75f;
    break;
  }
  case 3: {
    const TriangleIntersectionRecord<float> hit{1.5f, 0.25f, 0.5f};
    results[i] = hit.t == 1.5f && hit.u == 0.25f && hit.v == 0.5f;
    break;
  }
  case 4: {
    const SurfaceInteraction<double> hit{{1.0, 2.0, 3.0}, 4.0, {0.0, 0.0, 1.0},
                                         {0.0, 1.0, 0.0}, 99,  false};
    const BVHHit<double> bvh{3, 4.0, 0.2, 0.3};
    const TriangleIntersectionRecord<double> triangle{4.0, 0.2, 0.3};
    results[i] = hit.material_id == 99 && !hit.front_face && hit.p.z() == 3.0 &&
                 bvh.triangle_id == 3 && bvh.t == triangle.t &&
                 bvh.u == triangle.u;
    break;
  }
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  test_interactions<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "interactions test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "interactions GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
