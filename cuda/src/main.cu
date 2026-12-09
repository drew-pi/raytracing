#include <camera.h>

#include "gpu_scene.h"
#include "real_scene.h"
#include "render.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>

namespace {

int positive_int(const char *value) {
  const int number = std::stoi(value);
  if (number <= 0)
    throw std::invalid_argument("width and samples must be positive");
  return number;
}

} // namespace

int main(int argc, char **argv) {
  try {
    int width = 320;
    int samples = 4;
    bool full = false;
    bool custom_width = false;
    bool custom_samples = false;
    std::filesystem::path output = "real_scene_gpu.ppm";

    for (int i = 1; i < argc; ++i) {
      const std::string arg = argv[i];
      if (arg == "--full") {
        full = true;
      } else if (arg == "--width" && i + 1 < argc) {
        width = positive_int(argv[++i]);
        custom_width = true;
      } else if (arg == "--samples" && i + 1 < argc) {
        samples = positive_int(argv[++i]);
        custom_samples = true;
      } else if (arg == "--output" && i + 1 < argc) {
        output = argv[++i];
      } else if (arg == "--help") {
        std::cout << "Usage: raytracer_cuda [--full] [--width N] [--samples N] "
                     "[--output FILE]\n";
        return EXIT_SUCCESS;
      } else {
        throw std::invalid_argument("unknown or incomplete argument: " + arg);
      }
    }

    std::cerr << "Loading forward-facing dragon and glass scene on CPU...\n";
    const auto data = real_scene::load(RAYTRACER_PROJECT_ROOT);
    std::cerr << "CPU BVH: " << data.nodes.size() << " nodes, "
              << data.triangles.size() << " triangles\n";

    Camera<grid::Scalar> camera;
    camera.aspect_ratio = data.camera.aspect_ratio;
    camera.image_width =
        custom_width ? width : (full ? data.camera.image_width : width);
    camera.samples_per_pixel =
        custom_samples ? samples
                       : (full ? data.camera.samples_per_pixel : samples);
    camera.max_depth = data.camera.max_depth;
    camera.vfov = data.camera.vfov;
    camera.look_from = {grid::Scalar(data.camera.look_from.x), grid::Scalar(data.camera.look_from.y),
                        grid::Scalar(data.camera.look_from.z)};
    camera.look_at = {grid::Scalar(data.camera.look_at.x), grid::Scalar(data.camera.look_at.y),
                      grid::Scalar(data.camera.look_at.z)};
    camera.v_up = {grid::Scalar(data.camera.v_up.x), grid::Scalar(data.camera.v_up.y), grid::Scalar(data.camera.v_up.z)};
    camera.initialize();

    const GpuScene scene(data);
    const auto pixels = render_image(camera, scene);

    std::ofstream image(output);
    if (!image)
      throw std::runtime_error("cannot open output file: " + output.string());
    image << "P3\n"
          << camera.image_width << ' ' << camera.height() << "\n255\n";
    for (const auto &pixel : pixels)
      image << pixel.r << ' ' << pixel.g << ' ' << pixel.b << '\n';
    image.close();
    if (!image)
      throw std::runtime_error("failed writing output file: " +
                               output.string());
    std::cerr << "Wrote " << output << '\n';
    return EXIT_SUCCESS;
  } catch (const std::exception &error) {
    std::cerr << "raytracer_cuda: " << error.what() << '\n';
    return EXIT_FAILURE;
  }
}
