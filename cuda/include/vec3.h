#pragma once

#include <cassert>
#include <cfloat>
#include <cmath>
#include <concepts>
#include <cstddef>

#include <utility.h>

template <std::floating_point T> class vec3 {

private:
  T e[3]{};

public:
  __host__ __device__ constexpr vec3() noexcept = default;

  __host__ __device__ constexpr vec3(T x, T y, T z) noexcept : e{x, y, z} {}

  [[nodiscard]] __host__ __device__ constexpr T x() const noexcept {
    return e[0];
  }
  [[nodiscard]] __host__ __device__ constexpr T y() const noexcept {
    return e[1];
  }
  [[nodiscard]] __host__ __device__ constexpr T z() const noexcept {
    return e[2];
  }

  [[nodiscard]] __host__ __device__ constexpr vec3 operator-() const noexcept {
    return vec3(-e[0], -e[1], -e[2]);
  }

  __host__ __device__ constexpr T operator[](std::size_t i) const noexcept {
    assert(i < 3);
    return e[i];
  }
  __host__ __device__ constexpr T &operator[](std::size_t i) noexcept {
    assert(i < 3);
    return e[i];
  }

  __host__ __device__ constexpr vec3 &operator+=(const vec3 &v) noexcept {
    e[0] += v.e[0];
    e[1] += v.e[1];
    e[2] += v.e[2];
    return *this;
  }

  __host__ __device__ constexpr vec3 &operator*=(const vec3 &v) noexcept {
    e[0] *= v.e[0];
    e[1] *= v.e[1];
    e[2] *= v.e[2];
    return *this;
  }

  __host__ __device__ constexpr vec3 &operator*=(T t) noexcept {
    e[0] *= t;
    e[1] *= t;
    e[2] *= t;
    return *this;
  }

  __host__ __device__ constexpr vec3 &operator/=(T t) noexcept {
    assert(t != T{0});
    return *this *= 1 / t;
  }

  [[nodiscard]] __host__ __device__ constexpr T squared_norm() const noexcept {
    return e[0] * e[0] + e[1] * e[1] + e[2] * e[2];
  }

  [[nodiscard]] __host__ __device__ T length() const noexcept {
    return std::sqrt(squared_norm());
  }

  [[nodiscard]] __device__ static vec3<T> random(rng::State &state) {
    return vec3(random_real<T>(state), random_real<T>(state),
                random_real<T>(state));
  }

  [[nodiscard]] __device__ static vec3<T> random(T min, T max,
                                                 rng::State &state) {
    return vec3(random_real<T>(min, max, state),
                random_real<T>(min, max, state),
                random_real<T>(min, max, state));
  }

  static constexpr T minimum_length_squared = std::same_as<T, float>
                                                  ? static_cast<T>(FLT_MIN)
                                                  : static_cast<T>(DBL_MIN);

  // Utilizes Marsaglia’s sphere method
  [[nodiscard]] __device__ static vec3<T>
  random_unit_vector(rng::State &state) {
    const T z = random_real<T>(T{-1}, T{1}, state);
    const T phi = random_real<T>(T{0}, T{2} * degree_to_radians(T{180}), state);
    const T r = std::sqrt(T{1} - z * z);
    return {r * std::cos(phi), r * std::sin(phi), z};
  }

  [[nodiscard]] __device__ static vec3<T>
  random_on_hemisphere(const vec3<T> &normal, rng::State &state) {
    auto unit = random_unit_vector(state);

    if (dot(unit, normal) > T{0})
      return unit;
    else
      return -unit;
  }

  [[nodiscard]] __host__ __device__ static vec3<T>
  reflect(const vec3<T> &v, const vec3<T> &normal) {
    return v - 2 * dot(v, normal) * normal;
  }

  [[nodiscard]] __host__ __device__ bool near_zero() const noexcept {
    constexpr T threshold =
        T{100} * (std::same_as<T, float> ? static_cast<T>(FLT_EPSILON)
                                         : static_cast<T>(DBL_EPSILON));

    return std::abs(e[0]) < threshold && std::abs(e[1]) < threshold &&
           std::abs(e[2]) < threshold;
  }

  // friend function definitions

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator+(const vec3<T> &u, const vec3<T> &v) noexcept {
    return vec3(u.e[0] + v.e[0], u.e[1] + v.e[1], u.e[2] + v.e[2]);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator+(T t, const vec3<T> &v) noexcept {
    return vec3(t + v.e[0], t + v.e[1], t + v.e[2]);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator+(const vec3<T> &v, T t) noexcept {
    return t + v;
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator-(const vec3<T> &u, const vec3<T> &v) noexcept {
    return vec3(u.e[0] - v.e[0], u.e[1] - v.e[1], u.e[2] - v.e[2]);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator-(T t, const vec3<T> &v) noexcept {
    return vec3(t - v.e[0], t - v.e[1], t - v.e[2]);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator-(const vec3<T> &v, T t) noexcept {
    return vec3(v.e[0] - t, v.e[1] - t, v.e[2] - t);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator*(const vec3<T> &u, const vec3<T> &v) noexcept {
    return vec3(u.e[0] * v.e[0], u.e[1] * v.e[1], u.e[2] * v.e[2]);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator*(T t, const vec3<T> &v) noexcept {
    return vec3(t * v.e[0], t * v.e[1], t * v.e[2]);
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator*(const vec3<T> &v, T t) noexcept {
    return t * v;
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  operator/(const vec3<T> &v, T t) noexcept {
    assert(t != T{0});
    return (1 / t) * v;
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  dot(const vec3<T> &u, const vec3<T> &v) noexcept {
    return u.e[0] * v.e[0] + u.e[1] * v.e[1] + u.e[2] * v.e[2];
  }

  [[nodiscard]] friend __host__ __device__ constexpr auto
  cross(const vec3<T> &u, const vec3<T> &v) noexcept {
    return vec3(u.e[1] * v.e[2] - u.e[2] * v.e[1],
                u.e[2] * v.e[0] - u.e[0] * v.e[2],
                u.e[0] * v.e[1] - u.e[1] * v.e[0]);
  }

  [[nodiscard]] friend __host__ __device__ auto
  unit_vector(const vec3<T> &v) noexcept {
    auto len = v.length();
    assert(len != T{0});
    return v / len;
  }
};

template <std::floating_point T> using point3 = vec3<T>;
