#pragma once

#include "build_options.h"
#include "counters.h"
#include "scalar.h"

#include <algorithm>
#include <array>
#include <charconv>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string_view>
#include <vector>

namespace grid {
using Clock = std::chrono::steady_clock;
inline double elapsed(Clock::time_point start) {
  return std::chrono::duration<double, std::milli>(Clock::now() - start)
      .count();
}

struct Options {
  std::filesystem::path root;
  int width = 2400;
  int samples = 768;
  BvhBuildOptions bvh;
};

template <class T> T positive(std::string_view text) {
  T value{};
  const auto [end, ec] =
      std::from_chars(text.data(), text.data() + text.size(), value);
  if (ec != std::errc{} || end != text.data() + text.size() ||
      !std::isfinite(value) || value <= 0)
    throw std::invalid_argument("Expected a finite positive value");
  return value;
}

inline Options parse(int argc, char **argv) {
  Options options;
  for (int i = 1; i < argc; ++i) {
    const std::string_view key(argv[i]);
    if (++i == argc)
      throw std::invalid_argument("Missing option value");
    const std::string_view value(argv[i]);
    if (key == "--root")
      options.root = value;
    else if (key == "--width")
      options.width = positive<int>(value);
    else if (key == "--samples")
      options.samples = positive<int>(value);
    else if (key == "--sah-ratio")
      options.bvh.sah_ratio = positive<double>(value);
    else if (key == "--leaf-threshold")
      options.bvh.leaf_threshold = positive<std::size_t>(value);
    else
      throw std::invalid_argument("Unknown grid trial option");
  }
  if (options.root.empty())
    throw std::invalid_argument("--root is required");
  return options;
}

struct TreeStats {
  std::size_t nodes = 0, depth = 0, bytes = 0;
  std::map<std::uint32_t, std::size_t> leaves;
};

template <class Nodes, class Indexes>
TreeStats inspect_tree(const Nodes &nodes, const Indexes &indexes) {
  TreeStats stats;
  stats.nodes = nodes.size();
  stats.bytes = nodes.size() * sizeof(typename Nodes::value_type) +
                indexes.size() * sizeof(typename Indexes::value_type);
  std::vector<std::pair<std::size_t, std::size_t>> pending{{0, 0}};
  while (!pending.empty()) {
    const auto [index, depth] = pending.back();
    pending.pop_back();
    const auto &node = nodes.at(index);
    stats.depth = std::max(stats.depth, depth);
    if (node.primitive_count)
      ++stats.leaves[node.primitive_count];
    else {
      pending.emplace_back(index + 1, depth + 1);
      pending.emplace_back(node.offset, depth + 1);
    }
  }
  return stats;
}

struct Trial {
  double scene_ms = 0, prepare_ms = 0, build_ms = 0, export_ms = 0, upload_ms = 0,
         render_ms = 0, readback_ms = 0;
  int width = 0, height = 0, samples = 0;
  unsigned stack_max = 0, overflow_pixels = 0;
  bool finite_pixels = true;
  TreeStats tree;
  std::vector<Counts> bounces;
  std::array<double, 3> checksum{};

  template <class Pixel> void add_pixel(const Pixel &pixel) {
    if (!std::isfinite(pixel.x()) || !std::isfinite(pixel.y()) ||
        !std::isfinite(pixel.z())) {
      finite_pixels = false;
      return;
    }
    checksum[0] += pixel.x();
    checksum[1] += pixel.y();
    checksum[2] += pixel.z();
  }

  void write() const {
    std::cout << std::setprecision(17) << "{\"precision\":\"" << precision
              << "\",\"width\":" << width << ",\"height\":" << height
              << ",\"samples\":" << samples << ",\"scene_ms\":" << scene_ms
              << ",\"prepare_ms\":" << prepare_ms
              << ",\"export_ms\":" << export_ms
              << ",\"build_ms\":" << build_ms << ",\"upload_ms\":" << upload_ms
              << ",\"render_ms\":" << render_ms
              << ",\"readback_ms\":" << readback_ms << ",\"checksum\":["
              << checksum[0] << ',' << checksum[1] << ',' << checksum[2]
              << "],\"finite_pixels\":" << (finite_pixels ? "true" : "false")
              << ",\"diagnostics\":{\"nodes\":" << tree.nodes
              << ",\"max_depth\":" << tree.depth
              << ",\"bvh_bytes\":" << tree.bytes
              << ",\"stack_max\":" << stack_max
              << ",\"overflow_pixels\":" << overflow_pixels
              << ",\"leaf_sizes\":{";
    bool first = true;
    for (const auto &[size, count] : tree.leaves) {
      if (!first)
        std::cout << ',';
      first = false;
      std::cout << '"' << size << "\":" << count;
    }
    std::cout << "},\"bounces\":[";
    for (std::size_t i = 0; i < bounces.size(); ++i) {
      if (i)
        std::cout << ',';
      const auto &c = bounces[i];
      std::cout << "{\"rays\":" << c.rays << ",\"box_tests\":" << c.box_tests
                << ",\"triangle_tests\":" << c.triangle_tests << '}';
    }
    std::cout << "]}}\n";
  }
};
} // namespace grid
