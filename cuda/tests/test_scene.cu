#include <cuda_check.h>
#include <scene.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 6;

__global__ void test_scene(Scene<float> scene, bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  const Interval<float> range(0.001f, 100.0f);
  const Ray<float> front(V(0.25f, 0.25f, 2.0f), V(0.0f, 0.0f, -1.0f), 0.5f);
  SurfaceInteraction<float> hit{};
  std::size_t stack[1];
  switch (i) {
  case 0:
    results[i] =
        scene.hit(front, range, stack, 1, hit) == BVHTraversalResult::Hit &&
        hit.p.x() == 0.25f && hit.p.z() == 0.0f && hit.t == 2.0f &&
        hit.front_face && hit.material_id == 1;
    break;
  case 1:
    results[i] =
        scene.hit(front, range, stack, 1, hit) == BVHTraversalResult::Hit &&
        hit.geometric_normal.z() == 1.0f && hit.shading_normal.z() > 0.0f &&
        hit.shading_normal.y() > 0.0f;
    break;
  case 2: {
    const Ray<float> back(V(0.25f, 0.25f, -2.0f), V(0.0f, 0.0f, 1.0f));
    results[i] =
        scene.hit(back, range, stack, 1, hit) == BVHTraversalResult::Hit &&
        !hit.front_face && hit.geometric_normal.z() == -1.0f &&
        hit.shading_normal.z() < 0.0f;
    break;
  }
  case 3: {
    const Ray<float> miss(V(3.0f, 3.0f, 2.0f), V(0.0f, 0.0f, -1.0f));
    results[i] =
        scene.hit(miss, range, stack, 1, hit) == BVHTraversalResult::Miss;
    break;
  }
  case 4: {
    auto flat = scene;
    const V flat_normals[3] = {V(), V(), V()};
    flat.mesh.normals = flat_normals;
    results[i] =
        flat.hit(front, range, stack, 1, hit) == BVHTraversalResult::Hit &&
        hit.shading_normal.x() == 0.0f && hit.shading_normal.y() == 0.0f &&
        hit.shading_normal.z() == 1.0f;
    break;
  }
  case 5:
    results[i] = scene.materials[scene.mesh.triangle(0).material_id].type ==
                 Material<float>::Type::Metal;
    break;
  }
}

} // namespace

int main() {
  point3<float> *positions = nullptr;
  vec3<float> *normals = nullptr;
  SceneTriangle *triangles = nullptr;
  Material<float> *materials = nullptr;
  BVHNode<float> *nodes = nullptr;
  std::uint32_t *indexes = nullptr;
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&positions, 3 * sizeof(point3<float>)));
  CUDA_CHECK(cudaMallocManaged(&normals, 3 * sizeof(vec3<float>)));
  CUDA_CHECK(cudaMallocManaged(&triangles, sizeof(SceneTriangle)));
  CUDA_CHECK(cudaMallocManaged(&materials, 2 * sizeof(Material<float>)));
  CUDA_CHECK(cudaMallocManaged(&nodes, sizeof(BVHNode<float>)));
  CUDA_CHECK(cudaMallocManaged(&indexes, sizeof(std::uint32_t)));
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  positions[0] = {0.0f, 0.0f, 0.0f};
  positions[1] = {1.0f, 0.0f, 0.0f};
  positions[2] = {0.0f, 1.0f, 0.0f};
  normals[0] = normals[1] = normals[2] = {0.0f, 1.0f, 1.0f};
  triangles[0] = {{0, 1, 2}, 1};
  materials[0] = Material<float>::lambertian(Color<float>(0.5f, 0.5f, 0.5f));
  materials[1] = Material<float>::metal(Color<float>(0.8f, 0.6f, 0.4f));
  nodes[0] = {triangle_bounding_box(positions[0], positions[1], positions[2]),
              0, 1, 0};
  indexes[0] = 0;

  const Scene<float> scene{{positions, normals, triangles, 3, 1},
                           materials,
                           2,
                           {nodes, 1, indexes, 1}};
  test_scene<<<1, test_count>>>(scene, results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "scene test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  CUDA_CHECK(cudaFree(indexes));
  CUDA_CHECK(cudaFree(nodes));
  CUDA_CHECK(cudaFree(materials));
  CUDA_CHECK(cudaFree(triangles));
  CUDA_CHECK(cudaFree(normals));
  CUDA_CHECK(cudaFree(positions));
  std::cout << "scene GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
