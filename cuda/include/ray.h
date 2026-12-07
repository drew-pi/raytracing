#pragma once

#include <concepts>
#include <vec3.h>

template <std::floating_point T> class Ray {

private:
  point3<T> orig;
  vec3<T> dir;
  T t{};

  [[nodiscard]] __host__ __device__ static constexpr T
  inverse_component(T value) noexcept {
    return value == T{0} ? T{0} : T{1} / value;
  }

public:
  __host__ __device__ constexpr Ray() noexcept = default;

  __host__ __device__ constexpr Ray(const point3<T> &o, const vec3<T> &d, T t)
      : orig(o), dir(d), t(t) {}

  __host__ __device__ constexpr Ray(const point3<T> &o,
                                    const vec3<T> &d) noexcept
      : Ray(o, d, T{0}) {}

  __host__ __device__ constexpr Ray(const point3<T> &o) noexcept
      : Ray(o, vec3<T>(T{0}, T{0}, T{0})) {}

  // uses a const reference so after the underlying object is
  // destroyedcannot retain the reference
  [[nodiscard]] __host__ __device__ constexpr const point3<T> &
  origin() const noexcept {
    return orig;
  }

  // uses a const reference so after the underlying object is destroyedcannot
  // retain the reference
  [[nodiscard]] __host__ __device__ constexpr const vec3<T> &
  direction() const noexcept {
    return dir;
  }

  [[nodiscard]] __host__ __device__ constexpr T time() const noexcept {
    return t;
  }

  [[nodiscard]] __host__ __device__ constexpr point3<T> at(T t) const noexcept {
    return orig + t * dir;
  }

  [[nodiscard]] __host__ __device__ constexpr vec3<T>
  invert_direction() const noexcept {
    return vec3<T>(inverse_component(dir.x()), inverse_component(dir.y()),
                   inverse_component(dir.z()));
  }
};
