#include "../../grid/trial.h"
#include "scenes/real_scene.h"

#include <scene.h>

int main(int argc, char **argv) {
  try {
    const auto options = grid::parse(argc, argv);
    grid::Trial result;
    auto start = grid::Clock::now();
    auto [camera, meshes] = create_real_scene<grid::Scalar>(options.root);
    result.scene_ms = grid::elapsed(start);
    result.width = camera.image_width = options.width;
    result.samples = camera.samples_per_pixel = options.samples;
    result.height = std::max(1, int(camera.image_width / camera.aspect_ratio));

    Scene<grid::Scalar> scene;
    start = grid::Clock::now();
    scene.prepare(std::move(meshes));
    result.prepare_ms = grid::elapsed(start);
    start = grid::Clock::now();
    scene.build_bvh(options.bvh);
    result.build_ms = grid::elapsed(start);
    result.tree = grid::inspect_tree(scene.bvh().export_nodes(),
                                     scene.bvh().export_indexes());

    constexpr int workers = 16;
    std::vector<std::vector<DepthCounters>> counters(
        workers, std::vector<DepthCounters>(camera.max_depth));
    result.bounces.resize(camera.max_depth);
    start = grid::Clock::now();
    const auto pixels = camera.render_pixels(scene, workers, false, &counters);
    result.render_ms = grid::elapsed(start);
    for (const auto &worker : counters)
      for (std::size_t i = 0; i < worker.size(); ++i) {
        result.bounces[i].rays += worker[i].rays;
        result.bounces[i].box_tests += worker[i].box_tests;
        result.bounces[i].triangle_tests += worker[i].triangle_tests;
      }
    for (const auto &pixel : pixels)
      result.add_pixel(pixel);
    result.write();
    return 0;
  } catch (const std::exception &error) {
    std::cerr << "CPU grid trial: " << error.what() << '\n';
    return 1;
  }
}
