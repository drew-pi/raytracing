#include <bvh.h>
#include <cuda_check.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 8;

__global__ void test_bvh(BVH<float> bvh, Mesh<float> mesh, bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  const Interval<float> range(0.001f, 100.0f);
  std::size_t stack[2];
  BVHHit<float> out{};
  switch (i) {
  case 0: {
    const Ray<float> ray(V(0.2f, 0.2f, 3.0f), V(0.0f, 0.0f, -1.0f));
    results[i] =
        bvh.hit(ray, range, mesh, stack, 2, out) == BVHTraversalResult::Hit &&
        out.triangle_id == 1 && out.t == 2.0f && out.u == 0.2f && out.v == 0.2f;
    break;
  }
  case 1: {
    const Ray<float> ray(V(0.2f, 0.2f, -1.0f), V(0.0f, 0.0f, 1.0f));
    results[i] =
        bvh.hit(ray, range, mesh, stack, 2, out) == BVHTraversalResult::Hit &&
        out.triangle_id == 0 && out.t == 1.0f;
    break;
  }
  case 2: {
    const Ray<float> ray(V(2.0f, 2.0f, 3.0f), V(0.0f, 0.0f, -1.0f));
    results[i] =
        bvh.hit(ray, range, mesh, stack, 2, out) == BVHTraversalResult::Miss;
    break;
  }
  case 3: {
    const Ray<float> ray(V(0.2f, 0.2f, 3.0f), V(0.0f, 0.0f, -1.0f));
    results[i] = bvh.hit(ray, range, mesh, stack, 0, out) ==
                 BVHTraversalResult::StackOverflow;
    break;
  }
  case 4: {
    const Ray<float> ray(V(0.2f, 0.2f, 3.0f), V(0.0f, 0.0f, -1.0f));
    results[i] = bvh.hit(ray, Interval<float>(0.001f, 1.5f), mesh, stack, 2,
                         out) == BVHTraversalResult::Miss;
    break;
  }
  case 5: {
    const BVH<float> empty{nullptr, 0, nullptr, 0};
    results[i] = empty.hit(Ray<float>(V(0.0f, 0.0f, 0.0f)), range, mesh, stack,
                           2, out) == BVHTraversalResult::Miss;
    break;
  }
  case 6: {
    const BVH<float> leaf{bvh.nodes + 1, 1, bvh.indexes, 2};
    const Ray<float> ray(V(0.2f, 0.2f, 3.0f), V(0.0f, 0.0f, -1.0f));
    results[i] =
        leaf.hit(ray, range, mesh, stack, 0, out) == BVHTraversalResult::Hit &&
        out.triangle_id == 0 && out.t == 3.0f;
    break;
  }
  case 7: {
    const Ray<float> ray(V(0.2f, 0.2f, 3.0f), V(0.0f, 0.0f, -1.0f));
    results[i] = bvh.hit(ray, Interval<float>(2.0f, 3.5f), mesh, stack, 2,
                         out) == BVHTraversalResult::Hit &&
                 out.triangle_id == 0 && out.t == 3.0f;
    break;
  }
  }
}

} // namespace

int main() {
  point3<float> *positions = nullptr;
  vec3<float> *normals = nullptr;
  SceneTriangle *triangles = nullptr;
  BVHNode<float> *nodes = nullptr;
  std::uint32_t *indexes = nullptr;
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&positions, 6 * sizeof(point3<float>)));
  CUDA_CHECK(cudaMallocManaged(&normals, 6 * sizeof(vec3<float>)));
  CUDA_CHECK(cudaMallocManaged(&triangles, 2 * sizeof(SceneTriangle)));
  CUDA_CHECK(cudaMallocManaged(&nodes, 3 * sizeof(BVHNode<float>)));
  CUDA_CHECK(cudaMallocManaged(&indexes, 2 * sizeof(std::uint32_t)));
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  positions[0] = {0.0f, 0.0f, 0.0f};
  positions[1] = {1.0f, 0.0f, 0.0f};
  positions[2] = {0.0f, 1.0f, 0.0f};
  positions[3] = {0.0f, 0.0f, 1.0f};
  positions[4] = {1.0f, 0.0f, 1.0f};
  positions[5] = {0.0f, 1.0f, 1.0f};
  for (int i = 0; i < 6; ++i)
    normals[i] = {0.0f, 0.0f, 1.0f};
  triangles[0] = {{0, 1, 2}, 3};
  triangles[1] = {{3, 4, 5}, 5};
  indexes[0] = 0;
  indexes[1] = 1;

  const auto lower =
      triangle_bounding_box(positions[0], positions[1], positions[2]);
  const auto upper =
      triangle_bounding_box(positions[3], positions[4], positions[5]);
  nodes[0] = {BoundingBox<float>(lower, upper), 2, 0, 2};
  nodes[1] = {lower, 0, 1, 0};
  nodes[2] = {upper, 1, 1, 0};

  const Mesh<float> mesh{positions, normals, triangles, 6, 2};
  const BVH<float> bvh{nodes, 3, indexes, 2};
  test_bvh<<<1, test_count>>>(bvh, mesh, results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "bvh test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  CUDA_CHECK(cudaFree(indexes));
  CUDA_CHECK(cudaFree(nodes));
  CUDA_CHECK(cudaFree(triangles));
  CUDA_CHECK(cudaFree(normals));
  CUDA_CHECK(cudaFree(positions));
  std::cout << "bvh GPU tests: " << passed << '/' << test_count << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
