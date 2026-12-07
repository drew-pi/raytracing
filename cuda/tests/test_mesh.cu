#include <cuda_check.h>
#include <mesh.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 5;

__global__ void test_mesh(Mesh<float> mesh, bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  switch (i) {
  case 0:
    results[i] = mesh.vertex_count == 3 && mesh.triangle_count == 1;
    break;
  case 1:
    results[i] = mesh.position(0).x() == 0.0f && mesh.position(1).x() == 1.0f &&
                 mesh.position(2).y() == 1.0f;
    break;
  case 2:
    results[i] = mesh.normal(0).z() == 1.0f && mesh.normal(2).z() == 1.0f;
    break;
  case 3: {
    const auto triangle = mesh.triangle(0);
    results[i] = triangle.vertices.v0 == 0 && triangle.vertices.v1 == 1 &&
                 triangle.vertices.v2 == 2 && triangle.material_id == 7;
    break;
  }
  case 4: {
    const auto triangle = mesh.triangle(0);
    const auto edge1 = mesh.position(triangle.vertices.v1) -
                       mesh.position(triangle.vertices.v0);
    const auto edge2 = mesh.position(triangle.vertices.v2) -
                       mesh.position(triangle.vertices.v0);
    results[i] = cross(edge1, edge2).z() == 1.0f;
    break;
  }
  }
}

} // namespace

int main() {
  point3<float> *positions = nullptr;
  vec3<float> *normals = nullptr;
  SceneTriangle *triangles = nullptr;
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&positions, 3 * sizeof(point3<float>)));
  CUDA_CHECK(cudaMallocManaged(&normals, 3 * sizeof(vec3<float>)));
  CUDA_CHECK(cudaMallocManaged(&triangles, sizeof(SceneTriangle)));
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  positions[0] = {0.0f, 0.0f, 0.0f};
  positions[1] = {1.0f, 0.0f, 0.0f};
  positions[2] = {0.0f, 1.0f, 0.0f};
  normals[0] = normals[1] = normals[2] = {0.0f, 0.0f, 1.0f};
  triangles[0] = {{0, 1, 2}, 7};

  const Mesh<float> mesh{positions, normals, triangles, 3, 1};
  test_mesh<<<1, test_count>>>(mesh, results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "mesh test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  CUDA_CHECK(cudaFree(triangles));
  CUDA_CHECK(cudaFree(normals));
  CUDA_CHECK(cudaFree(positions));
  std::cout << "mesh GPU tests: " << passed << '/' << test_count << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
