#pragma once

#include <curand_kernel.h>
#include <math_constants.h>

#include <cassert>
#include <concepts>
#include <cstdint>

template <std::floating_point T>
[[nodiscard]] __host__ __device__ constexpr T degree_to_radians(T degrees) {
  if constexpr (std::same_as<T, float>)
    return degrees * CUDART_PI_F / T{180};
  else
    return degrees * static_cast<T>(CUDART_PI) / T{180};
}

namespace rng {

// One cuRAND state per ray/pixel. Initialize once per GPU thread, not per draw.
struct State {
  curandStatePhilox4_32_10_t engine;

  __device__ State(std::uint64_t seed, std::uint64_t sequence) {
    curand_init(seed, sequence, 0, &engine);
  }
};

} // namespace rng

// cuRAND's uniform functions return values in (0, 1].
template <std::floating_point T>
[[nodiscard]] __device__ T random_real(rng::State &state) {
  if constexpr (std::same_as<T, float>)
    return curand_uniform(&state.engine);
  else
    return static_cast<T>(curand_uniform_double(&state.engine));
}

template <std::floating_point T>
[[nodiscard]] __device__ T random_real(T min, T max, rng::State &state) {
  assert(min <= max);
  if (min == max)
    return min;
  return min + (max - min) * random_real<T>(state);
}

[[nodiscard]] __device__ inline int random_int(int min, int max,
                                               rng::State &state) {
  assert(min <= max);
  const std::uint64_t span =
      static_cast<std::uint64_t>(static_cast<std::int64_t>(max) - min) + 1;
  return static_cast<int>(static_cast<std::int64_t>(min) +
                          curand(&state.engine) % span);
}
