#pragma once

#include <cassert>
#include <cmath>
#include <concepts>

template <std::floating_point T> class Interval {

public:
  T minimum;
  T maximum;

  __host__ __device__ constexpr Interval() noexcept
      : minimum(static_cast<T>(INFINITY)), maximum(-static_cast<T>(INFINITY)) {}

  __host__ __device__ constexpr Interval(const T min, const T max) noexcept
      : minimum(min), maximum(max) {}

  __host__ __device__ constexpr Interval(const Interval<T> &i1,
                                         const Interval<T> &i2) noexcept {
    minimum = i2.min() < i1.min() ? i2.min() : i1.min();
    maximum = i1.max() < i2.max() ? i2.max() : i1.max();
  }

  [[nodiscard]] __host__ __device__ constexpr bool is_empty() const noexcept {
    return minimum > maximum;
  }

  [[nodiscard]] __host__ __device__ constexpr bool
  contains(T t) const noexcept {
    return minimum <= t && t <= maximum;
  }

  [[nodiscard]] __host__ __device__ constexpr bool
  surrounds(T t) const noexcept {
    return minimum < t && t < maximum;
  }

  [[nodiscard]] __host__ __device__ constexpr T size() const noexcept {
    return maximum - minimum;
  }

  [[nodiscard]] __host__ __device__ static constexpr Interval empty() noexcept {
    return Interval();
  }

  [[nodiscard]] __host__ __device__ static constexpr Interval
  universe() noexcept {
    return Interval{-static_cast<T>(INFINITY), static_cast<T>(INFINITY)};
  }

  [[nodiscard]] __host__ __device__ static constexpr Interval
  standard() noexcept {
    return Interval{0.001, static_cast<T>(INFINITY)};
  }

  [[nodiscard]] __host__ __device__ constexpr T clamp(T t) const noexcept {
    assert(!is_empty());

    if (t < minimum) {
      return minimum;
    }
    if (t > maximum) {
      return maximum;
    }
    return t;
  }

  [[nodiscard]] __host__ __device__ constexpr Interval<T>
  expand(T delta) const noexcept {
    T padding = delta / T{2};
    return Interval(minimum - padding, maximum + padding);
  }

  [[nodiscard]] __host__ __device__ constexpr T min() const noexcept {
    return minimum;
  }

  [[nodiscard]] __host__ __device__ constexpr T max() const noexcept {
    return maximum;
  }

  [[nodiscard]] __host__ __device__ constexpr T mid() const noexcept {
    assert(std::isfinite(minimum) &&
           "Interval::mid() requires a finite minimum");
    assert(std::isfinite(maximum) &&
           "Interval::mid() requires a finite maximum");
    assert(minimum <= maximum &&
           "Interval::mid() requires a non-empty interval");

    // Subtracting endpoints of opposite signs can overflow even when the
    // midpoint is representable. Their sum cannot overflow in that case.
    if (minimum < T{0} && maximum > T{0})
      return (minimum + maximum) / T{2};
    return minimum + (maximum - minimum) / T{2};
  }
};
