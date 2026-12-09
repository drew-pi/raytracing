#pragma once

#include <cassert>
#include <cmath>
#include <concepts>
#include <cstddef>

#include <color.h>
#include <interval.h>
#include <scene.h>
#include <utility.h>
#include <vec3.h>

template <std::floating_point T> class Camera {
public:
  T aspect_ratio = T{1};
  int image_width = 100;
  int samples_per_pixel = 10;
  int max_depth = 10;
  T vfov = T{90};
  point3<T> look_from = point3<T>(T{0}, T{0}, T{0});
  point3<T> look_at = point3<T>(T{0}, T{0}, T{-1});
  vec3<T> v_up = vec3<T>(T{0}, T{1}, T{0});

  __host__ __device__ Camera() = default;

  [[nodiscard]] __host__ __device__ int height() const noexcept {
    return image_height;
  }

  // Run on the host before copying the camera into a GPU kernel.
  __host__ void initialize() noexcept {
    assert(aspect_ratio > T{0} && image_width > 0 && samples_per_pixel > 0);
    assert(max_depth >= 0);
    image_height = int(image_width / aspect_ratio);
    image_height = image_height < 1 ? 1 : image_height;
    pixel_samples_scale = T{1} / samples_per_pixel;
    camera_center = look_from;

    const T focal_length = (look_from - look_at).length();
    const T theta = degree_to_radians(vfov);
    const T h = std::tan(theta / T{2});
    const T viewport_height = T{2} * h * focal_length;
    const T viewport_width =
        viewport_height * (T(image_width) / T(image_height));

    const auto w = unit_vector(look_from - look_at);
    const auto u = unit_vector(cross(v_up, w));
    const auto v = cross(w, u);
    const auto viewport_u = viewport_width * u;
    const auto viewport_v = viewport_height * -v;
    pixel_delta_u = viewport_u / T(image_width);
    pixel_delta_v = viewport_v / T(image_height);

    const auto upper_left = camera_center - focal_length * w -
                            viewport_u / T{2} - viewport_v / T{2};
    pixel00 = upper_left + pixel_delta_u / T{2} + pixel_delta_v / T{2};
  }

  [[nodiscard]] __device__ Ray<T> get_ray(int i, int j,
                                          rng::State &state) const {
    const T offset_x = random_real<T>(state) - T{0.5};
    const T offset_y = random_real<T>(state) - T{0.5};
    const auto sample = pixel00 + (T(i) + offset_x) * pixel_delta_u +
                        (T(j) + offset_y) * pixel_delta_v;
    return Ray<T>(camera_center, sample - camera_center, random_real<T>(state));
  }

  // Returns false only if the caller's fixed traversal stack overflowed.
  [[nodiscard]] __device__ bool ray_color(const Ray<T> &ray,
                                          const Scene<T> &scene,
                                          rng::State &state,
                                          Color<T> &out,
                                          grid::Counts *stats = nullptr,
                                          unsigned *stack_max = nullptr) const {
    Color<T> throughput(T{1}, T{1}, T{1});
    Ray<T> current_ray = ray;
    std::size_t stack[64];

    for (int depth = 0; depth < max_depth; ++depth) {
      auto *bounce = stats ? &stats[depth] : nullptr;
      if (bounce) ++bounce->rays;
      SurfaceInteraction<T> hit{};
      const auto result =
          scene.hit(current_ray, Interval<T>::standard(), stack, 64, hit, bounce, stack_max);
      if (result == BVHTraversalResult::StackOverflow)
        return false;
      if (result == BVHTraversalResult::Hit) {
        assert(hit.material_id < scene.material_count);
        ScatterRecord<T> scatter{};
        if (scene.materials[hit.material_id].scatter(current_ray, hit, state,
                                                     scatter)) {
          throughput *= scatter.attenuation;
          current_ray = scatter.scattered;
          continue;
        }
        out = Color<T>(T{0}, T{0}, T{0});
        return true;
      }

      const auto unit = unit_vector(current_ray.direction());
      const T a = T{0.5} * (unit.y() + T{1});
      const Color<T> background = (T{1} - a) * Color<T>(T{1}, T{1}, T{1}) +
                                  a * Color<T>(T{0.5}, T{0.7}, T{1});
      out = throughput * background;
      return true;
    }
    out = Color<T>(T{0}, T{0}, T{0});
    return true;
  }

  // One GPU thread per pixel; the caller supplies a per-thread RNG state.
  [[nodiscard]] __device__ bool render_pixel(int i, int j,
                                             const Scene<T> &scene,
                                             rng::State &state,
                                             Color<T> &out,
                                          grid::Counts *stats = nullptr,
                                          unsigned *stack_max = nullptr) const {
    Color<T> sum(T{0}, T{0}, T{0});
    for (int sample = 0; sample < samples_per_pixel; ++sample) {
      Color<T> sample_color;
      if (!ray_color(get_ray(i, j, state), scene, state, sample_color, stats, stack_max))
        return false;
      sum += sample_color;
    }
    out = pixel_samples_scale * sum;
    return true;
  }

private:
  int image_height = 1;
  T pixel_samples_scale = T{1};
  point3<T> camera_center;
  point3<T> pixel00;
  vec3<T> pixel_delta_u;
  vec3<T> pixel_delta_v;
};
