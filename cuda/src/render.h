#pragma once

#include <camera.h>
#include <color.h>

#include "gpu_scene.h"

#include <vector>

[[nodiscard]] std::vector<RGB8> render_image(const Camera<grid::Scalar> &camera,
                                             const GpuScene &scene);
