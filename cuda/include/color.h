#pragma once

#include <cmath>
#include <concepts>
#include <ostream>

#include <interval.h>
#include <vec3.h>

template <std::floating_point T> using Color = vec3<T>;

template <std::floating_point T>
__host__ __device__ T linear_to_gamma(T linear) noexcept {

  if (linear > 0) {
    return std::sqrt(linear);
  }
  return 0;
}

struct RGB8 {
  int r, g, b;
};

template <std::floating_point T>
[[nodiscard]] __host__ __device__ RGB8 to_rgb8(const Color<T> &pixel_color) {

  auto r = pixel_color.x();
  auto g = pixel_color.y();
  auto b = pixel_color.z();

  // Apply a linear to gamma transform for gamma 2
  r = linear_to_gamma(r);
  g = linear_to_gamma(g);
  b = linear_to_gamma(b);

  // Translate the [0,1] component values to the byte range [0,255].
  const Interval<T> intensity(T{0}, T{0.999});
  return {int(256 * intensity.clamp(r)), int(256 * intensity.clamp(g)),
          int(256 * intensity.clamp(b))};
}

template <std::floating_point T>
void write_color(std::ostream &out, const Color<T> &pixel_color) {
  const auto rgb = to_rgb8(pixel_color);
  out << rgb.r << ' ' << rgb.g << ' ' << rgb.b << '\n';
}
