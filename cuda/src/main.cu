#include <camera.h>
#include <color.h>
#include <cuda_check.h>
#include <scene.h>

#include "real_scene.h"

#include <cuda_runtime.h>

#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

template <typename T> class DeviceBuffer {
public:
  explicit DeviceBuffer(std::size_t count) {
    if (count > std::numeric_limits<std::size_t>::max() / sizeof(T))
      throw std::runtime_error("GPU allocation size overflow");
    if (count != 0)
      CUDA_CHECK(cudaMalloc(&data_, count * sizeof(T)));
  }

  DeviceBuffer(const DeviceBuffer &) = delete;
  DeviceBuffer &operator=(const DeviceBuffer &) = delete;
  ~DeviceBuffer() {
    if (data_)
      cudaFree(data_);
  }

  void upload(const std::vector<T> &values) {
    if (!values.empty())
      CUDA_CHECK(cudaMemcpy(data_, values.data(), values.size() * sizeof(T),
                            cudaMemcpyHostToDevice));
  }

  [[nodiscard]] T *get() const noexcept { return data_; }

private:
  T *data_ = nullptr;
};

__global__ void render(Camera<double> camera, Scene<double> scene, RGB8 *pixels,
                       unsigned int *failures) {
  const std::size_t pixel =
      blockIdx.x * static_cast<std::size_t>(blockDim.x) + threadIdx.x;
  const std::size_t count =
      static_cast<std::size_t>(camera.image_width) * camera.height();
  if (pixel >= count)
    return;

  const int x = static_cast<int>(pixel % camera.image_width);
  const int y = static_cast<int>(pixel / camera.image_width);
  rng::State state(12345, static_cast<std::uint64_t>(pixel));
  Color<double> color;
  if (!camera.render_pixel(x, y, scene, state, color)) {
    atomicAdd(failures, 1u);
    return;
  }
  pixels[pixel] = to_rgb8(color);
}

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

    Camera<double> camera;
    camera.aspect_ratio = data.camera.aspect_ratio;
    camera.image_width =
        custom_width ? width : (full ? data.camera.image_width : width);
    camera.samples_per_pixel =
        custom_samples ? samples
                       : (full ? data.camera.samples_per_pixel : samples);
    camera.max_depth = data.camera.max_depth;
    camera.vfov = data.camera.vfov;
    camera.look_from = {data.camera.look_from.x, data.camera.look_from.y,
                        data.camera.look_from.z};
    camera.look_at = {data.camera.look_at.x, data.camera.look_at.y,
                      data.camera.look_at.z};
    camera.v_up = {data.camera.v_up.x, data.camera.v_up.y, data.camera.v_up.z};
    camera.initialize();

    if (data.positions.size() >= std::numeric_limits<std::uint32_t>::max() ||
        data.triangles.size() >= std::numeric_limits<std::uint32_t>::max() ||
        data.materials.size() >= std::numeric_limits<std::uint32_t>::max())
      throw std::runtime_error("GPU scene exceeds 32-bit index limits");

    std::vector<point3<double>> positions;
    std::vector<vec3<double>> normals;
    std::vector<SceneTriangle> triangles;
    std::vector<Material<double>> materials;
    std::vector<BVHNode<double>> nodes;
    positions.reserve(data.positions.size());
    normals.reserve(data.normals.size());
    triangles.reserve(data.triangles.size());
    materials.reserve(data.materials.size());
    nodes.reserve(data.nodes.size());

    for (const auto &v : data.positions)
      positions.emplace_back(v.x, v.y, v.z);
    for (const auto &v : data.normals)
      normals.emplace_back(v.x, v.y, v.z);
    for (const auto &v : data.triangles)
      triangles.push_back({{v.v0, v.v1, v.v2}, v.material_id});
    for (const auto &m : data.materials) {
      switch (m.type) {
      case real_scene::MaterialType::Lambertian:
        materials.push_back(
            Material<double>::lambertian({m.albedo.x, m.albedo.y, m.albedo.z}));
        break;
      case real_scene::MaterialType::Dielectric:
        materials.push_back(Material<double>::dielectric(m.refractive_index));
        break;
      case real_scene::MaterialType::Metal:
        materials.push_back(
            Material<double>::metal({m.albedo.x, m.albedo.y, m.albedo.z}));
        break;
      }
    }
    for (const auto &n : data.nodes)
      nodes.push_back({BoundingBox<double>({n.minimum[0], n.maximum[0]},
                                           {n.minimum[1], n.maximum[1]},
                                           {n.minimum[2], n.maximum[2]}),
                       n.offset, n.primitive_count, n.split_axis});

    DeviceBuffer<point3<double>> gpu_positions(positions.size());
    DeviceBuffer<vec3<double>> gpu_normals(normals.size());
    DeviceBuffer<SceneTriangle> gpu_triangles(triangles.size());
    DeviceBuffer<Material<double>> gpu_materials(materials.size());
    DeviceBuffer<BVHNode<double>> gpu_nodes(nodes.size());
    DeviceBuffer<std::uint32_t> gpu_indexes(data.indexes.size());
    const std::size_t pixel_count =
        static_cast<std::size_t>(camera.image_width) * camera.height();
    DeviceBuffer<RGB8> gpu_pixels(pixel_count);
    DeviceBuffer<unsigned int> gpu_failures(1);

    gpu_positions.upload(positions);
    gpu_normals.upload(normals);
    gpu_triangles.upload(triangles);
    gpu_materials.upload(materials);
    gpu_nodes.upload(nodes);
    gpu_indexes.upload(data.indexes);
    CUDA_CHECK(cudaMemset(gpu_failures.get(), 0, sizeof(unsigned int)));

    const Scene<double> scene{{gpu_positions.get(), gpu_normals.get(),
                               gpu_triangles.get(),
                               static_cast<std::uint32_t>(positions.size()),
                               static_cast<std::uint32_t>(triangles.size())},
                              gpu_materials.get(),
                              static_cast<std::uint32_t>(materials.size()),
                              {gpu_nodes.get(), nodes.size(), gpu_indexes.get(),
                               data.indexes.size()}};

    constexpr int threads = 128;
    const auto blocks =
        static_cast<unsigned int>((pixel_count + threads - 1) / threads);
    std::cerr << "Rendering " << camera.image_width << 'x' << camera.height()
              << " at " << camera.samples_per_pixel << " spp on GPU...\n";
    render<<<blocks, threads>>>(camera, scene, gpu_pixels.get(),
                                gpu_failures.get());
    CUDA_CHECK(cudaGetLastError());
    CUDA_CHECK(cudaDeviceSynchronize());
    unsigned int failures = 0;
    CUDA_CHECK(cudaMemcpy(&failures, gpu_failures.get(), sizeof(failures),
                          cudaMemcpyDeviceToHost));
    if (failures)
      throw std::runtime_error("BVH traversal stack overflow in " +
                               std::to_string(failures) + " pixels");

    std::vector<RGB8> pixels(pixel_count);
    CUDA_CHECK(cudaMemcpy(pixels.data(), gpu_pixels.get(),
                          pixel_count * sizeof(RGB8), cudaMemcpyDeviceToHost));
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
