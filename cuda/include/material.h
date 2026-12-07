#pragma once

#include <cassert>
#include <cmath>
#include <concepts>

#include <color.h>
#include <interactions.h>
#include <ray.h>
#include <utility.h>
#include <vec3.h>

template <std::floating_point T> struct ScatterRecord {
  Ray<T> scattered;
  Color<T> attenuation;
};

// GPU materials are values; SurfaceInteraction::material_id indexes an array
// of these values instead of referring to a CPU polymorphic object.
template <std::floating_point T> struct Material {
  enum class Type { Lambertian, Dielectric, Metal };

  Type type;
  Color<T> albedo;
  T refractive_index;

  [[nodiscard]] __host__ __device__ static constexpr Material
  lambertian(const Color<T> &albedo) noexcept {
    return {Type::Lambertian, albedo, T{1}};
  }

  [[nodiscard]] __host__ __device__ static constexpr Material
  dielectric(T index) noexcept {
    assert(index > T{0} && std::isfinite(index));
    return {Type::Dielectric, Color<T>(T{1}, T{1}, T{1}), index};
  }

  [[nodiscard]] __host__ __device__ static constexpr Material
  metal(const Color<T> &albedo) noexcept {
    return {Type::Metal, albedo, T{1}};
  }

  // Returns false when the ray is absorbed; `out` is only set on success.
  [[nodiscard]] __device__ bool scatter(const Ray<T> &ray_in,
                                        const SurfaceInteraction<T> &hit,
                                        rng::State &state,
                                        ScatterRecord<T> &out) const {
    switch (type) {
    case Type::Lambertian: {
      auto scatter_dir =
          hit.shading_normal + vec3<T>::random_unit_vector(state);
      scatter_dir = scatter_dir.near_zero() ? hit.shading_normal : scatter_dir;
      if (dot(scatter_dir, hit.geometric_normal) <= T{0})
        return false;
      out = {Ray<T>(hit.p, scatter_dir, ray_in.time()), albedo};
      return true;
    }
    case Type::Dielectric: {
      const auto incoming = unit_vector(ray_in.direction());
      const auto &normal = hit.geometric_normal;
      const T eta = hit.front_face ? T{1} / refractive_index : refractive_index;
      const T cosine = dot(-incoming, normal);
      const T cos_theta =
          cosine < T{0} ? T{0} : (cosine > T{1} ? T{1} : cosine);
      const T remaining = T{1} - cos_theta * cos_theta;
      const T sin_theta = std::sqrt(remaining > T{0} ? remaining : T{0});

      const T r0_base = (T{1} - eta) / (T{1} + eta);
      const T r0 = r0_base * r0_base;
      const T one_minus_cos = T{1} - cos_theta;
      const T reflectance = r0 + (T{1} - r0) * one_minus_cos * one_minus_cos *
                                     one_minus_cos * one_minus_cos *
                                     one_minus_cos;

      vec3<T> direction;
      if (eta * sin_theta > T{1} || random_real<T>(state) < reflectance) {
        direction = vec3<T>::reflect(incoming, normal);
      } else {
        const auto perpendicular = eta * (incoming + cos_theta * normal);
        const T parallel_squared = T{1} - perpendicular.squared_norm();
        const auto parallel =
            -std::sqrt(parallel_squared > T{0} ? parallel_squared : T{0}) *
            normal;
        direction = perpendicular + parallel;
      }

      out = {Ray<T>(hit.p, direction, ray_in.time()),
             Color<T>(T{1}, T{1}, T{1})};
      return true;
    }
    case Type::Metal: {
      const auto reflection =
          vec3<T>::reflect(ray_in.direction(), hit.shading_normal);
      if (dot(reflection, hit.geometric_normal) <= T{0})
        return false;
      out = {Ray<T>(hit.p, reflection, ray_in.time()), albedo};
      return true;
    }
    }
    return false;
  }
};
