#pragma once

namespace grid {
#ifdef RAYTRACER_GRID_FLOAT
using Scalar = float;
inline constexpr auto precision = "float";
#else
using Scalar = double;
inline constexpr auto precision = "double";
#endif
} // namespace grid
