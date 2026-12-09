#pragma once

#include "../../../grid/build_options.h"

#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <vector>

// Plain host data shared between the CPU-only scene builder and main.cu.
// Neither translation unit includes the other's CPU/GPU ray-tracing headers.
namespace real_scene {

struct Vector3 {
  double x, y, z;
};

struct Triangle {
  std::uint32_t v0, v1, v2, material_id;
};

struct Node {
  double minimum[3];
  double maximum[3];
  std::size_t offset;
  std::uint32_t primitive_count;
  std::uint8_t split_axis;
};

enum class MaterialType : std::uint8_t { Lambertian, Dielectric, Metal };

struct Material {
  MaterialType type;
  Vector3 albedo;
  double refractive_index;
};

struct Camera {
  double aspect_ratio;
  int image_width;
  int samples_per_pixel;
  int max_depth;
  double vfov;
  Vector3 look_from, look_at, v_up;
};

struct Timings {
  double scene_ms = 0, prepare_ms = 0, build_ms = 0, export_ms = 0;
};

struct Data {
  Camera camera;
  std::vector<Vector3> positions;
  std::vector<Vector3> normals;
  std::vector<Triangle> triangles;
  std::vector<Material> materials;
  std::vector<Node> nodes;
  std::vector<std::uint32_t> indexes;
};

[[nodiscard]] Data load(const std::filesystem::path &project_root,
                        BvhBuildOptions options = {}, Timings *timings = nullptr);

} // namespace real_scene
