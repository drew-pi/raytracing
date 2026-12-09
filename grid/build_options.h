#pragma once

#include <cstddef>

struct BvhBuildOptions {
  double sah_ratio = 2.0;
  std::size_t leaf_threshold = 3;
};
