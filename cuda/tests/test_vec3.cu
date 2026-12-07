#include <cuda_check.h>
#include <vec3.h>

#include <cuda_runtime.h>

#include <cmath>
#include <cstdlib>
#include <iostream>

namespace {

constexpr int test_count = 13;

__device__ bool close(float a, float b, float tolerance = 1e-5f) {
  return fabsf(a - b) < tolerance;
}

__device__ bool close_vector(const vec3<float> &a, const vec3<float> &b) {
  return close(a.x(), b.x()) && close(a.y(), b.y()) && close(a.z(), b.z());
}

__global__ void test_vec3(bool *results) {
  const int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= test_count)
    return;

  using V = vec3<float>;
  const V a(1.0f, 2.0f, 3.0f);
  const V b(4.0f, 5.0f, 6.0f);
  switch (i) {
  case 0: {
    V v;
    v[0] = 7.0f;
    results[i] = v.x() == 7.0f && v.y() == 0.0f && v.z() == 0.0f &&
                 static_cast<const V &>(v)[0] == 7.0f && a[2] == 3.0f;
    break;
  }
  case 1:
    results[i] = close_vector(-a, V(-1.0f, -2.0f, -3.0f)) &&
                 close_vector(a + b, V(5.0f, 7.0f, 9.0f)) &&
                 close_vector(a - b, V(-3.0f, -3.0f, -3.0f));
    break;
  case 2:
    results[i] = close_vector(a + 2.0f, V(3.0f, 4.0f, 5.0f)) &&
                 close_vector(2.0f + a, V(3.0f, 4.0f, 5.0f)) &&
                 close_vector(a - 2.0f, V(-1.0f, 0.0f, 1.0f)) &&
                 close_vector(4.0f - a, V(3.0f, 2.0f, 1.0f));
    break;
  case 3:
    results[i] = close_vector(a * b, V(4.0f, 10.0f, 18.0f)) &&
                 close_vector(a * 2.0f, V(2.0f, 4.0f, 6.0f)) &&
                 close_vector(2.0f * a, V(2.0f, 4.0f, 6.0f)) &&
                 close_vector(b / 2.0f, V(2.0f, 2.5f, 3.0f));
    break;
  case 4: {
    V v = a;
    v += b;
    v *= V(2.0f, 1.0f, 0.5f);
    v *= 2.0f;
    v /= 2.0f;
    results[i] = close_vector(v, V(10.0f, 7.0f, 4.5f));
    break;
  }
  case 5:
    results[i] =
        dot(a, b) == 32.0f && close_vector(cross(a, b), V(-3.0f, 6.0f, -3.0f));
    break;
  case 6:
    results[i] =
        a.squared_norm() == 14.0f &&
        close(V(3.0f, 4.0f, 0.0f).length(), 5.0f) &&
        close_vector(unit_vector(V(0.0f, 3.0f, 4.0f)), V(0.0f, 0.6f, 0.8f));
    break;
  case 7:
    results[i] =
        close_vector(V::reflect(V(1.0f, -1.0f, 0.0f), V(0.0f, 1.0f, 0.0f)),
                     V(1.0f, 1.0f, 0.0f));
    break;
  case 8:
    results[i] = V().near_zero() && !a.near_zero() &&
                 V(V::minimum_length_squared, 0.0f, 0.0f).near_zero();
    break;
  case 9: {
    rng::State state(42, i);
    bool in_range = true;
    for (int draw = 0; draw < 128; ++draw) {
      const V v = V::random(state);
      in_range &= v.x() > 0.0f && v.x() <= 1.0f && v.y() > 0.0f &&
                  v.y() <= 1.0f && v.z() > 0.0f && v.z() <= 1.0f;
    }
    results[i] = in_range;
    break;
  }
  case 10: {
    rng::State state(42, i);
    bool in_range = true;
    for (int draw = 0; draw < 128; ++draw) {
      const V v = V::random(-2.0f, 3.0f, state);
      in_range &= v.x() >= -2.0f && v.x() <= 3.0f && v.y() >= -2.0f &&
                  v.y() <= 3.0f && v.z() >= -2.0f && v.z() <= 3.0f;
    }
    results[i] = in_range;
    break;
  }
  case 11: {
    rng::State state(42, i);
    bool unit = true;
    for (int draw = 0; draw < 128; ++draw)
      unit &= close(V::random_unit_vector(state).length(), 1.0f, 2e-5f);
    results[i] = unit;
    break;
  }
  case 12: {
    rng::State state(42, i);
    const V normal(0.0f, 0.0f, 1.0f);
    bool hemisphere = true;
    for (int draw = 0; draw < 128; ++draw) {
      const V v = V::random_on_hemisphere(normal, state);
      hemisphere &= dot(v, normal) >= 0.0f && close(v.length(), 1.0f, 2e-5f);
    }
    results[i] = hemisphere;
    break;
  }
  }
}

} // namespace

int main() {
  bool *results = nullptr;
  CUDA_CHECK(cudaMallocManaged(&results, test_count * sizeof(bool)));

  test_vec3<<<1, test_count>>>(results);
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaDeviceSynchronize());

  int passed = 0;
  for (int i = 0; i < test_count; ++i) {
    if (results[i])
      ++passed;
    else
      std::cerr << "vec3 test " << i << " failed\n";
  }
  CUDA_CHECK(cudaFree(results));
  std::cout << "vec3 GPU tests: " << passed << '/' << test_count << " passed\n";
  return passed == test_count ? EXIT_SUCCESS : EXIT_FAILURE;
}
