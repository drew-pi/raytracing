#pragma once

#include <camera.h>
#include <color.h>

#include "gpu_scene.h"

#include <vector>

template <std::floating_point T>
[[nodiscard]] std::vector<RGB8> render_image(const Camera<T> &camera,
                                             const GpuScene<T> &scene);
