#include <camera.h>
#include <cuda_check.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 7;

__device__ bool close(float a, float b) { return fabsf(a - b) < 1e-5f; }

__global__ void test_camera(Camera<float> camera, Scene<float> empty,
                            Scene<float> metal, bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  rng::State state(42, i);
  Color<float> out;
  switch (i) {
  case 0: {
    const auto ray = camera.get_ray(0, 0, state);
    results[i] = ray.origin().x() == 0.0f && ray.origin().z() == 0.0f &&
                 ray.direction().z() < 0.0f && ray.time() > 0.0f &&
                 ray.time() <= 1.0f;
    break;
  }
  case 1:
    results[i] = camera.ray_color(Ray<float>(V(), V(0.0f, 0.0f, -1.0f)), empty,
                                  state, out) &&
                 close(out.x(), 0.75f) && close(out.y(), 0.85f) &&
                 close(out.z(), 1.0f);
    break;
  case 2:
    results[i] = camera.ray_color(Ray<float>(V(), V(0.0f, 1.0f, 0.0f)), empty,
                                  state, out) &&
                 close(out.x(), 0.5f) && close(out.y(), 0.7f) &&
                 close(out.z(), 1.0f);
    break;
  case 3: {
    auto zero_depth = camera;
    zero_depth.max_depth = 0;
    results[i] = zero_depth.ray_color(Ray<float>(V(), V(0.0f, 0.0f, -1.0f)),
                                      empty, state, out) &&
                 out.x() == 0.0f && out.y() == 0.0f && out.z() == 0.0f;
    break;
  }
  case 4:
    results[i] = camera.ray_color(Ray<float>(V(), V(0.0f, 0.0f, -1.0f)), metal,
                                  state, out) &&
                 close(out.x(), 0.6f) && close(out.y(), 0.51f) &&
                 close(out.z(), 0.4f);
    break;
  case 5:
    results[i] = camera.render_pixel(1, 1, empty, state, out) &&
                 out.x() >= 0.5f && out.x() <= 1.0f && out.y() >= 0.7f &&
                 out.y() <= 1.0f && out.z() == 1.0f;
    break;
  case 6: {
    rng::State same(42, i);
    Color<float> other;
    const bool first = camera.render_pixel(0, 0, empty, state, out);
    const bool second = camera.render_pixel(0, 0, empty, same, other);
    results[i] = first && second && out.x() == other.x() &&
                 out.y() == other.y() && out.z() == other.z();
    break;
  }
  }
}

} // namespace

int main() {
  Camera<float> camera;
  camera.image_width = 4;
  camera.aspect_ratio = 2.0f;
  camera.samples_per_pixel = 4;
  camera.max_depth = 3;
  camera.initialize();
  if (camera.height() != 2)
    return EXIT_FAILURE;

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
  CUDA_CHECK(cudaMallocManaged(&materials, sizeof(Material<float>)));
  CUDA_CHECK(cudaMallocManaged(&nodes, sizeof(BVHNode<float>)));
  CUDA_CHECK(cudaMallocManaged(&indexes, sizeof(std::uint32_t)));
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  positions[0] = {-10.0f, -10.0f, -1.0f};
  positions[1] = {10.0f, -10.0f, -1.0f};
  positions[2] = {0.0f, 10.0f, -1.0f};
  normals[0] = normals[1] = normals[2] = {0.0f, 0.0f, 1.0f};
  triangles[0] = {{0, 1, 2}, 0};
  materials[0] = Material<float>::metal(Color<float>(0.8f, 0.6f, 0.4f));
  nodes[0] = {triangle_bounding_box(positions[0], positions[1], positions[2]),
              0, 1, 0};
  indexes[0] = 0;

  const Scene<float> empty{
      {nullptr, nullptr, nullptr, 0, 0}, nullptr, 0, {nullptr, 0, nullptr, 0}};
  const Scene<float> metal{{positions, normals, triangles, 3, 1},
                           materials,
                           1,
                           {nodes, 1, indexes, 1}};
  test_camera<<<1, test_count>>>(camera, empty, metal, results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "camera test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  CUDA_CHECK(cudaFree(indexes));
  CUDA_CHECK(cudaFree(nodes));
  CUDA_CHECK(cudaFree(materials));
  CUDA_CHECK(cudaFree(triangles));
  CUDA_CHECK(cudaFree(normals));
  CUDA_CHECK(cudaFree(positions));
  std::cout << "camera GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
