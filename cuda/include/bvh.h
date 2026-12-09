#pragma once

#include "../../grid/counters.h"

#include <cassert>
#include <concepts>
#include <cstddef>
#include <cstdint>

#include <bound_box.h>
#include <interactions.h>
#include <mesh.h>
#include <triangle.h>

// Matches the CPU node layout so constructed nodes can be uploaded unchanged.
template <std::floating_point T> struct BVHNode {
  BoundingBox<T> box;
  std::size_t offset = 0; // right child, or first primitive in a leaf
  std::uint32_t primitive_count = 0;
  std::uint8_t split_axis = 0;
};

enum class BVHTraversalResult { Miss, Hit, StackOverflow };

// Non-owning device view of a BVH constructed and uploaded by the CPU.
template <std::floating_point T> struct BVH {
  const BVHNode<T> *nodes;
  std::size_t node_count;
  const std::uint32_t *indexes;
  std::size_t index_count;

  // `stack` is scratch space private to the calling GPU thread. An overflow
  // is reported rather than silently returning an incomplete closest hit.
  [[nodiscard]] __device__ BVHTraversalResult
  hit(const Ray<T> &ray, Interval<T> interval, const Mesh<T> &mesh,
      std::size_t *stack, std::size_t stack_capacity, BVHHit<T> &out,
      grid::Counts *stats = nullptr, unsigned *stack_max = nullptr) const {
    if (node_count == 0)
      return BVHTraversalResult::Miss;

    assert(nodes != nullptr && indexes != nullptr);
    assert(mesh.positions != nullptr && mesh.triangles != nullptr);
    const auto inverse_direction = ray.invert_direction();
    std::size_t stack_size = 0;
    std::size_t index = 0;
    bool found = false;

    while (true) {
      assert(index < node_count);
      const BVHNode<T> &node = nodes[index];
      if (stats) ++stats->box_tests;
      if (node.box.hit(ray, interval, inverse_direction)) {
        if (node.primitive_count == 0) {
          assert(node.offset < node_count && index + 1 < node_count);
          assert(node.split_axis < 3);
          if (stack_size == stack_capacity)
            return BVHTraversalResult::StackOverflow;

          const std::size_t left = index + 1;
          const std::size_t right = node.offset;
          if (ray.direction()[node.split_axis] < T{0}) {
            stack[stack_size++] = left;
            index = right;
          } else {
            stack[stack_size++] = right;
            index = left;
          }
          if (stack_max && stack_size > *stack_max)
            *stack_max = static_cast<unsigned>(stack_size);
          continue;
        }

        assert(node.offset + node.primitive_count <= index_count);
        if (stats) stats->triangle_tests += node.primitive_count;
        for (std::size_t i = 0; i < node.primitive_count; ++i) {
          const std::uint32_t triangle_id = indexes[node.offset + i];
          assert(triangle_id < mesh.triangle_count);
          const auto &vertices = mesh.triangle(triangle_id).vertices;
          TriangleIntersectionRecord<T> candidate{};
          if (intersect_triangle(ray, interval, mesh.position(vertices.v0),
                                 mesh.position(vertices.v1),
                                 mesh.position(vertices.v2), candidate)) {
            interval.maximum = candidate.t;
            out = {triangle_id, candidate.t, candidate.u, candidate.v};
            found = true;
          }
        }
      }

      if (stack_size == 0)
        break;
      index = stack[--stack_size];
    }
    return found ? BVHTraversalResult::Hit : BVHTraversalResult::Miss;
  }
};
