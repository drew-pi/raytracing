#pragma once

#include <cassert>
#include <concepts>
#include <cstddef>
#include <cstdint>

#include <bvh.h>
#include <material.h>
#include <mesh.h>

// GPU view; CPU-side scene construction and buffer lifetime are separate.
template <std::floating_point T> struct Scene {
  Mesh<T> mesh;
  const Material<T> *materials;
  std::uint32_t material_count;
  BVH<T> bvh;

  [[nodiscard]] __device__ BVHTraversalResult
  hit(const Ray<T> &ray, Interval<T> interval, std::size_t *stack,
      std::size_t stack_capacity, SurfaceInteraction<T> &out,
      grid::Counts *stats = nullptr, unsigned *stack_max = nullptr) const {
    BVHHit<T> candidate{};
    const auto result =
        bvh.hit(ray, interval, mesh, stack, stack_capacity, candidate, stats, stack_max);
    if (result != BVHTraversalResult::Hit)
      return result;

    const auto &triangle = mesh.triangle(candidate.triangle_id);
    const auto &vertices = triangle.vertices;
    assert(triangle.material_id < material_count);
    const auto &p0 = mesh.position(vertices.v0);
    const auto &p1 = mesh.position(vertices.v1);
    const auto &p2 = mesh.position(vertices.v2);

    const auto geometric_outward = unit_vector(cross(p1 - p0, p2 - p0));
    const bool front_face = dot(ray.direction(), geometric_outward) < T{0};
    auto shading_outward = geometric_outward;

    const auto &n0 = mesh.normal(vertices.v0);
    const auto &n1 = mesh.normal(vertices.v1);
    const auto &n2 = mesh.normal(vertices.v2);
    if (n0.squared_norm() > T{0} && n1.squared_norm() > T{0} &&
        n2.squared_norm() > T{0}) {
      const T w = T{1} - candidate.u - candidate.v;
      const auto blended = w * n0 + candidate.u * n1 + candidate.v * n2;
      if (blended.squared_norm() > T{0})
        shading_outward = unit_vector(blended);
      if (dot(shading_outward, geometric_outward) < T{0})
        shading_outward = -shading_outward;
    }

    out = {
        ray.at(candidate.t),
        candidate.t,
        front_face ? geometric_outward : -geometric_outward,
        front_face ? shading_outward : -shading_outward,
        triangle.material_id,
        front_face,
    };
    return BVHTraversalResult::Hit;
  }
};
