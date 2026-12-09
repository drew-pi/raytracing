#pragma once

#include "../../../grid/build_options.h"

#include <bound_box.h>
#include <interactions.h>
#include <mesh.h>
#include <triangle.h>

#ifdef RAYTRACER_TRAVERSAL_STATS
#include <diagnostic/stats.h>
#endif

#include <algorithm>
#include <cassert>
#include <cmath>
#include <concepts>
#include <limits>
#include <optional>
#include <span>
#include <vector>

#ifdef RAYTRACER_BVH_STATS
template <std::floating_point T> class BVH;
namespace diagnostic {
template <std::floating_point T> struct BVHStatistics;
template <std::floating_point T>
BVHStatistics<T> bvh_statistics(const BVH<T> &bvh);
} // namespace diagnostic
#endif

template <std::floating_point T> struct BVHNode {
  BoundingBox<T> box;

  // Combines two pieces of data (never both so this is fine)
  // internal: right-child index. leaf: first-primitive index.
  size_t offset = 0;
  std::uint32_t primitive_count = 0;
  std::uint8_t split_axis = 0;
};

template <std::floating_point T> class BVH {

private:
  std::vector<BVHNode<T>> nodes;
  std::vector<std::uint32_t> indexes;
  static constexpr T intersection_cost = T{0.5};
  T traversal_cost = T{1};

  size_t minimum_leaf_size = 3;

  struct BuildPrimitive {
    BoundingBox<T> box;
    point3<T> centroid;
    std::uint32_t primitive_id;
  };

  struct BuildData {
    std::vector<BuildPrimitive> primitives;
    BoundingBox<T> primitive_bounds = BoundingBox<T>::empty();
    BoundingBox<T> centroid_bounds = BoundingBox<T>::empty();
  };

  struct SplitCandidate {
    int axis = -1;
    size_t position = 0;
    T sah = std::numeric_limits<T>::infinity();
    BoundingBox<T> left_primitive_bounds = BoundingBox<T>::empty();
    BoundingBox<T> right_primitive_bounds = BoundingBox<T>::empty();
  };

  static constexpr int bin_count = 16;

  struct Bin {
    BoundingBox<T> primitive_bounds = BoundingBox<T>::empty();
    std::uint32_t count = 0;
  };

  struct BinningData {
    std::array<std::array<Bin, bin_count>, 3> bins{};
    std::array<T, 3> minimums{};
    std::array<T, 3> maximums{};
    std::array<T, 3> scales{};
  };

  struct BinnedSplitCandidate {
    int axis = -1;
    int bin = -1;
    T minimum = T{0};
    T maximum = T{0};
    T bin_scale = T{0};
    T sah = std::numeric_limits<T>::infinity();

    BoundingBox<T> left_primitive_bounds = BoundingBox<T>::empty();
    BoundingBox<T> right_primitive_bounds = BoundingBox<T>::empty();
  };

#ifdef RAYTRACER_BVH_STATS
  template <std::floating_point U>
  friend diagnostic::BVHStatistics<U>
  diagnostic::bvh_statistics(const BVH<U> &bvh);
#endif

  [[nodiscard]] static BuildData
  make_build_primitives(const std::vector<point3<T>> &positions,
                        const std::vector<SceneTriangle> &triangles) {
    std::vector<BuildPrimitive> primitives;
    BoundingBox<T> primitive_bounds = BoundingBox<T>::empty();
    BoundingBox<T> centroid_bounds = BoundingBox<T>::empty();

    primitives.reserve(triangles.size());

    for (std::uint32_t primitive_id = 0; primitive_id < triangles.size();
         ++primitive_id) {
      const BoundingBox<T> box =
          triangle_bounding_box<T>(triangles[primitive_id].vertices, positions);

      primitives.push_back(BuildPrimitive{
          box,
          box.centroid(),
          primitive_id,
      });

      primitive_bounds =
          BoundingBox<T>(primitives.back().box, primitive_bounds);
      centroid_bounds =
          BoundingBox<T>(primitives.back().centroid, centroid_bounds);
    }

    return BuildData{
        .primitives = std::move(primitives),
        .primitive_bounds = primitive_bounds,
        .centroid_bounds = centroid_bounds,
    };
  }

  void emit_leaf(const std::vector<BuildPrimitive> &primitives, size_t start,
                 size_t end, const BoundingBox<T> &bounds) {
    const size_t primitive_count = end - start;
    const size_t first_primitive = indexes.size();

    assert(primitive_count > 0);
    assert(primitive_count < std::numeric_limits<std::uint32_t>::max());

    for (size_t i = start; i < end; ++i) {
      indexes.push_back(primitives[i].primitive_id);
    }

    nodes.push_back(BVHNode<T>{
        bounds,
        first_primitive,
        static_cast<std::uint32_t>(primitive_count),
        0,
    });
  }

  [[nodiscard]] static int bin_index(const BuildPrimitive &primitive, T minimum,
                                     T bin_scale, int axis) {
    const int index =
        static_cast<int>((primitive.centroid[axis] - minimum) * bin_scale);

    return std::clamp(index, 0, bin_count - 1);
  }

  [[nodiscard]] static BinnedSplitCandidate
  evaluate_binned_splits(const std::array<Bin, bin_count> &bins, int axis,
                         T parent_surface_area, T minimum, T maximum,
                         T bin_scale) {

    assert(axis >= 0 && axis < 3);
    assert(parent_surface_area > T{0});

    const T inverse_parent_area = T{1} / parent_surface_area;

    BinnedSplitCandidate best{
        .axis = axis,
        .minimum = minimum,
        .maximum = maximum,
        .bin_scale = bin_scale,
    };

    // This axis cannot separate the primitives.
    if (minimum == maximum)
      return best;

    // suffix sweep (suffix[i] includes all i, i+1, ..., bin_count-1)
    std::array<BoundingBox<T>, bin_count> suffix_primitive_bounds;
    std::array<std::uint32_t, bin_count> suffix_counts{};

    suffix_primitive_bounds[bin_count - 1] =
        bins[bin_count - 1].primitive_bounds;
    suffix_counts[bin_count - 1] = bins[bin_count - 1].count;

    for (int i = bin_count - 2; i >= 0; --i) {
      suffix_primitive_bounds[i] =
          BoundingBox(suffix_primitive_bounds[i + 1], bins[i].primitive_bounds);

      suffix_counts[i] = bins[i].count + suffix_counts[i + 1];
    }

    // prefix sweep (prefix includes all 0, ..., i)
    BoundingBox<T> left_primitive_bounds = BoundingBox<T>::empty();
    std::uint32_t left_count = 0;

    for (int i = 0; i < bin_count - 1; ++i) {
      left_primitive_bounds =
          BoundingBox<T>(left_primitive_bounds, bins[i].primitive_bounds);
      left_count += bins[i].count;

      const std::uint32_t right_count = suffix_counts[i + 1];

      if (left_count == 0 || right_count == 0)
        continue;

      const T sah =
          (left_primitive_bounds.surface_area() * T(left_count) +
           suffix_primitive_bounds[i + 1].surface_area() * T(right_count)) *
          inverse_parent_area;

      if (sah < best.sah) {
        best.bin = i;
        best.sah = sah;

        best.left_primitive_bounds = left_primitive_bounds;
        best.right_primitive_bounds = suffix_primitive_bounds[i + 1];
      }
    }

    return best;
  }

  [[nodiscard]] static BinningData
  make_binning_data(const std::vector<BuildPrimitive> &primitives, size_t start,
                    size_t end, const BoundingBox<T> &centroid_bounds) {

    BinningData data;

    // std::array<std::array<Bin, bin_count>, 3> bins{};

    // std::array<T, 3> minimums;
    // std::array<T, 3> maximums;
    // std::array<T, 3> bin_scales{};

    for (int axis = 0; axis < 3; ++axis) {
      data.minimums[axis] = centroid_bounds.minimum(axis);
      data.maximums[axis] = centroid_bounds.maximum(axis);

      if (data.maximums[axis] > data.minimums[axis]) {
        data.scales[axis] =
            T(bin_count) / (data.maximums[axis] - data.minimums[axis]);
      }
    }

    for (size_t i = start; i < end; ++i) {
      const BuildPrimitive &primitive = primitives[i];

      for (int axis = 0; axis < 3; ++axis) {
        if (data.maximums[axis] == data.minimums[axis])
          continue;

        Bin &bin = data.bins[axis][bin_index(primitive, data.minimums[axis],
                                             data.scales[axis], axis)];

        ++bin.count;
        bin.primitive_bounds =
            BoundingBox<T>(bin.primitive_bounds, primitive.box);
      }
    }

    return data;
  }

  [[nodiscard]] static auto centroid_comparator(int axis) {
    assert(axis >= 0 && axis < 3);

    return [axis](const BuildPrimitive &a, const BuildPrimitive &b) {
      const T a_centroid = a.centroid[axis];
      const T b_centroid = b.centroid[axis];

      if (a_centroid < b_centroid)
        return true;
      if (b_centroid < a_centroid)
        return false;

      return a.primitive_id < b.primitive_id;
    };
  }

  [[nodiscard]] SplitCandidate
  degenerate_split(std::vector<BuildPrimitive> &primitives, size_t start,
                   size_t end, int axis, T parent_surface_area) {

    const size_t middle = start + (end - start) / 2;

    std::nth_element(primitives.begin() + start, primitives.begin() + middle,
                     primitives.begin() + end, centroid_comparator(axis));

    BoundingBox<T> left_primitive_bounds = BoundingBox<T>::empty();
    BoundingBox<T> right_primitive_bounds = BoundingBox<T>::empty();

    for (size_t i = start; i < middle; ++i) {
      left_primitive_bounds =
          BoundingBox<T>(primitives[i].box, left_primitive_bounds);
    }

    for (size_t i = middle; i < end; ++i) {
      right_primitive_bounds =
          BoundingBox<T>(primitives[i].box, right_primitive_bounds);
    }

    const T sah =
        (left_primitive_bounds.surface_area() / parent_surface_area) *
            T(middle - start) +
        (right_primitive_bounds.surface_area() / parent_surface_area) *
            T(end - middle);

    return SplitCandidate{
        .axis = axis,
        .position = middle,
        .sah = sah,
        .left_primitive_bounds = left_primitive_bounds,
        .right_primitive_bounds = right_primitive_bounds,
    };
  }

  [[nodiscard]] BinnedSplitCandidate
  find_best_split(std::vector<BuildPrimitive> &primitives, size_t start,
                  size_t end, const BoundingBox<T> &primitive_bounds,
                  const BoundingBox<T> &centroid_bounds) {

    const BinningData data =
        make_binning_data(primitives, start, end, centroid_bounds);

    const T parent_surface_area = primitive_bounds.surface_area();
    BinnedSplitCandidate best;

    for (int axis = 0; axis < 3; ++axis) {
      if (data.minimums[axis] == data.maximums[axis])
        continue;

      const auto candidate = evaluate_binned_splits(
          data.bins[axis], axis, parent_surface_area, data.minimums[axis],
          data.maximums[axis], data.scales[axis]);

      if (candidate.sah < best.sah)
        best = candidate;
    }

    return best;
  }

  [[nodiscard]] std::optional<SplitCandidate>
  choose_and_apply_split(std::vector<BuildPrimitive> &primitives, size_t start,
                         size_t end, const BoundingBox<T> &primitive_bounds,
                         const BoundingBox<T> &centroid_bounds) {
    const size_t primitive_count = end - start;
    const T leaf_cost = T(primitive_count) * intersection_cost;

    const BinnedSplitCandidate candidate = find_best_split(
        primitives, start, end, primitive_bounds, centroid_bounds);

    if (candidate.axis < 0 || candidate.bin < 0) {
      const T parent_area = primitive_bounds.surface_area();
      const int axis = primitive_bounds.longest_axis();

      SplitCandidate split =
          degenerate_split(primitives, start, end, axis, parent_area);

      const T split_cost = traversal_cost + intersection_cost * split.sah;

      if (leaf_cost <= split_cost)
        return std::nullopt;

      return split;
    }

    const T split_cost = traversal_cost + intersection_cost * candidate.sah;

    if (leaf_cost <= split_cost)
      return std::nullopt;

    const auto middle = std::partition(
        primitives.begin() + start, primitives.begin() + end,
        [&](const BuildPrimitive &primitive) {
          return bin_index(primitive, candidate.minimum, candidate.bin_scale,
                           candidate.axis) <= candidate.bin;
        });

    const size_t position = static_cast<size_t>(middle - primitives.begin());

    assert(position > start && position < end);

    return SplitCandidate{
        .axis = candidate.axis,
        .position = position,
        .sah = candidate.sah,
        .left_primitive_bounds = candidate.left_primitive_bounds,
        .right_primitive_bounds = candidate.right_primitive_bounds,
    };
  }

  void build_range(std::vector<BuildPrimitive> &primitives, size_t start,
                   size_t end, const BoundingBox<T> &primitive_bounds,
                   const BoundingBox<T> &centroid_bounds) {

    assert(start < end);
    assert(end <= primitives.size());

    const size_t primitive_count = end - start;

    if (primitive_count <= minimum_leaf_size) {
      emit_leaf(primitives, start, end, primitive_bounds);
      return;
    }

    const auto split = choose_and_apply_split(
        primitives, start, end, primitive_bounds, centroid_bounds);

    if (!split) {
      emit_leaf(primitives, start, end, primitive_bounds);
      return;
    }

    const size_t position = split->position;

    assert(position > start && position < end);
    assert(std::isfinite(split->sah));

    const size_t node_index = nodes.size();

    nodes.push_back(BVHNode<T>{
        primitive_bounds,
        0,
        0,
        static_cast<std::uint8_t>(split->axis),
    });

    BoundingBox<T> left_centroid_bounds = BoundingBox<T>::empty();
    BoundingBox<T> right_centroid_bounds = BoundingBox<T>::empty();

    for (size_t i = start; i < position; ++i)
      left_centroid_bounds =
          BoundingBox<T>(left_centroid_bounds, primitives[i].centroid);

    for (size_t i = position; i < end; ++i)
      right_centroid_bounds =
          BoundingBox<T>(primitives[i].centroid, right_centroid_bounds);

    build_range(primitives, start, position, split->left_primitive_bounds,
                left_centroid_bounds);

    const size_t right_child = nodes.size();

    build_range(primitives, position, end, split->right_primitive_bounds,
                right_centroid_bounds);

    nodes[node_index].offset = right_child;
  }

public:
  BVH() = default;

  BVH(const std::vector<point3<T>> &positions,
      const std::vector<SceneTriangle> &triangles,
      BvhBuildOptions options = {})
      : traversal_cost(T(options.sah_ratio) * intersection_cost),
        minimum_leaf_size(options.leaf_threshold) {
    assert(!triangles.empty());
    assert(triangles.size() < std::numeric_limits<std::uint32_t>::max());

    auto data = make_build_primitives(positions, triangles);

    indexes.reserve(triangles.size());
    nodes.reserve(triangles.size());

    build_range(data.primitives, 0, data.primitives.size(),
                data.primitive_bounds, data.centroid_bounds);
  }

  [[nodiscard]] const std::vector<BVHNode<T>> &export_nodes() const noexcept {
    return nodes;
  }

  [[nodiscard]] const std::vector<std::uint32_t> &
  export_indexes() const noexcept {
    return indexes;
  }

  [[nodiscard]] constexpr BoundingBox<T> bounding_box() const {
    assert(!nodes.empty());
    return nodes.front().box;
  }

  [[nodiscard]] std::optional<BVHHit<T>>
  hit(const Ray<T> &r, Interval<T> interval,
      std::span<const point3<T>> positions,
      std::span<const SceneTriangle> triangles) const {
    assert(!nodes.empty());

#ifdef RAYTRACER_TRAVERSAL_STATS
    auto *stats = diagnostic::active_counters;
#endif

    // Each thread gets its own persistent stack, reused across calls.
    // clear() removes elements but preserves capacity to avoid reallocations.
    thread_local std::vector<size_t> stack;
    stack.clear();

    std::optional<BVHHit<T>> closest_hit;
    const auto axis_direction_inv = r.invert_direction();

    size_t index = 0;

    while (true) {
      assert(index < nodes.size());
      const BVHNode<T> &node = nodes[index];

      // Test the box
#ifdef RAYTRACER_TRAVERSAL_STATS
      if (stats)
        ++stats->box_tests;
#endif
      if (node.box.hit(r, interval, axis_direction_inv)) {
#ifdef RAYTRACER_TRAVERSAL_STATS
        if (stats)
          ++stats->box_hits;
#endif

        // internal node
        if (node.primitive_count == 0) {
          assert(node.offset < nodes.size());
          assert(index + 1 < nodes.size());
          assert(node.split_axis < 3);

          const size_t left = index + 1;
          const size_t right = node.offset;

          // Defer one child; visit the preferred child without a push/pop
          // pair.

          // Heuristic for skipping less likely subtrees
          //
          // Try the lower-coordinate child first for positive directions, and
          // the higher-coordinate child first for negative directions. Push
          // order is reversed because the stack is LIFO.
          if (r.direction()[node.split_axis] < T{0}) {
            stack.push_back(left);
            index = right;
          } else {
            stack.push_back(right);
            index = left;
          }

          continue;
        }

        // leaf
#ifdef RAYTRACER_TRAVERSAL_STATS
        if (stats)
          ++stats->leaf_visits;
#endif
        for (size_t i = 0; i < node.primitive_count; ++i) {
          const size_t primitive_index = node.offset + i;
          const auto triangle_id = indexes[primitive_index];
          const auto &triangle = triangles[triangle_id];
          const auto &vertices = triangle.vertices;

#ifdef RAYTRACER_TRAVERSAL_STATS
          if (stats)
            ++stats->triangle_tests;
#endif
          auto candidate = intersect_triangle<T>(
              r, interval, positions[vertices.v0], positions[vertices.v1],
              positions[vertices.v2]);

          if (candidate) {
#ifdef RAYTRACER_TRAVERSAL_STATS
            if (stats)
              ++stats->triangle_hits;
#endif
            interval = Interval<T>{interval.min(), candidate->t};
            closest_hit = BVHHit<T>{
                triangle_id,
                candidate->t,
                candidate->u,
                candidate->v,
            };
          }
        }
      }

      // A miss or completed leaf finishes this branch.
      if (stack.empty())
        break;

      index = stack.back();
      stack.pop_back();
    }

    return closest_hit;
  }
};

#ifdef RAYTRACER_BVH_STATS
#include <diagnostic/bvh_stats.h>
#endif
