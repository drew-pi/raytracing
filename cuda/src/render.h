#pragma once

#include <camera.h>
#include <color.h>

#include "gpu_scene.h"

#include <vector>

[[nodiscard]] std::vector<RGB8> render_image(const Camera<double> &camera,
                                             const GpuScene &scene);
