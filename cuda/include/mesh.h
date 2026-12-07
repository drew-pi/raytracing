#pragma once

#include <cassert>
#include <concepts>
#include <cstdint>

#include <vec3.h>

struct TriangleIndices {
  std::uint32_t v0;
  std::uint32_t v1;
  std::uint32_t v2;
};

struct SceneTriangle {
  TriangleIndices vertices;
  std::uint32_t material_id;
};

// Non-owning view of arrays uploaded from the host. Pointers must reference
// GPU-accessible memory and remain valid for the duration of GPU work.
template <std::floating_point T> struct Mesh {
  const point3<T> *positions;
  const vec3<T> *normals;
  const SceneTriangle *triangles;
  std::uint32_t vertex_count;
  std::uint32_t triangle_count;

  [[nodiscard]] __host__ __device__ const point3<T> &
  position(std::uint32_t index) const noexcept {
    assert(index < vertex_count);
    return positions[index];
  }

  [[nodiscard]] __host__ __device__ const vec3<T> &
  normal(std::uint32_t index) const noexcept {
    assert(index < vertex_count);
    return normals[index];
  }

  [[nodiscard]] __host__ __device__ const SceneTriangle &
  triangle(std::uint32_t index) const noexcept {
    assert(index < triangle_count);
    return triangles[index];
  }
};
