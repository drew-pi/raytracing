#include <cuda_check.h>
#include <material.h>

#include <cuda_runtime.h>

#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 7;

__global__ void test_material(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  const V normal(0.0f, 0.0f, 1.0f);
  const SurfaceInteraction<float> hit{
      {1.0f, 2.0f, 3.0f}, 2.0f, normal, normal, 0, true};
  const Ray<float> ray(V(0.0f, 0.0f, 5.0f), V(0.0f, 0.0f, -1.0f), 0.75f);
  rng::State state(42, i);
  ScatterRecord<float> out{};

  switch (i) {
  case 0: {
    const auto material =
        Material<float>::lambertian(Color<float>(0.2f, 0.3f, 0.4f));
    results[i] = material.scatter(ray, hit, state, out) &&
                 dot(out.scattered.direction(), normal) > 0.0f &&
                 out.scattered.origin().x() == 1.0f &&
                 out.scattered.time() == 0.75f && out.attenuation.x() == 0.2f &&
                 out.attenuation.z() == 0.4f;
    break;
  }
  case 1: {
    const auto material =
        Material<float>::lambertian(Color<float>(1.0f, 1.0f, 1.0f));
    const SurfaceInteraction<float> back{
        {0.0f, 0.0f, 0.0f}, 0.0f, normal, -normal, 0, false};
    results[i] = !material.scatter(ray, back, state, out);
    break;
  }
  case 2: {
    const auto material =
        Material<float>::metal(Color<float>(0.8f, 0.6f, 0.4f));
    results[i] = material.scatter(ray, hit, state, out) &&
                 out.scattered.direction().z() == 1.0f &&
                 out.attenuation.y() == 0.6f && out.scattered.time() == 0.75f;
    break;
  }
  case 3: {
    const auto material =
        Material<float>::metal(Color<float>(1.0f, 1.0f, 1.0f));
    const Ray<float> exiting(V(0.0f, 0.0f, 0.0f), normal);
    results[i] = !material.scatter(exiting, hit, state, out);
    break;
  }
  case 4: {
    const auto material = Material<float>::dielectric(1.0f);
    results[i] = material.scatter(ray, hit, state, out) &&
                 out.scattered.direction().z() == -1.0f &&
                 out.attenuation.x() == 1.0f && out.attenuation.z() == 1.0f &&
                 out.scattered.time() == 0.75f;
    break;
  }
  case 5: {
    const auto material = Material<float>::dielectric(1.5f);
    const SurfaceInteraction<float> inside{
        {0.0f, 0.0f, 0.0f},   0.0f, V(0.0f, 0.0f, -1.0f),
        V(0.0f, 0.0f, -1.0f), 0,    false};
    const Ray<float> angled(V(0.0f, 0.0f, 0.0f), V(0.8f, 0.0f, 0.6f));
    results[i] = material.scatter(angled, inside, state, out) &&
                 out.scattered.direction().x() == 0.8f &&
                 out.scattered.direction().z() == -0.6f;
    break;
  }
  case 6: {
    const auto material = Material<double>::metal(Color<double>(0.1, 0.2, 0.3));
    const SurfaceInteraction<double> double_hit{
        {1.0, 2.0, 3.0}, 2.0, {0.0, 0.0, 1.0}, {0.0, 0.0, 1.0}, 0, true};
    ScatterRecord<double> double_out{};
    const Ray<double> double_ray(point3<double>(0.0, 0.0, 5.0),
                                 vec3<double>(0.0, 0.0, -1.0), 0.5);
    results[i] = material.scatter(double_ray, double_hit, state, double_out) &&
                 double_out.attenuation.y() == 0.2 &&
                 double_out.scattered.direction().z() == 1.0;
    break;
  }
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));
  test_material<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "material test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "material GPU tests: " << passed << '/' << test_count
            << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
