#pragma once

#include <concepts>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <vector>

// Plain host data shared between the CPU-only scene builder and main.cu.
// Neither translation unit includes the other's CPU/GPU ray-tracing headers.
namespace real_scene {

template <std::floating_point T> struct Vector3 {
  T x, y, z;
};

struct Triangle {
  std::uint32_t v0, v1, v2, material_id;
};

template <std::floating_point T> struct Node {
  T minimum[3];
  T maximum[3];
  std::size_t offset;
  std::uint32_t primitive_count;
  std::uint8_t split_axis;
};

enum class MaterialType : std::uint8_t { Lambertian, Dielectric, Metal };

template <std::floating_point T> struct Material {
  MaterialType type;
  Vector3<T> albedo;
  T refractive_index;
};

template <std::floating_point T> struct Camera {
  T aspect_ratio;
  int image_width;
  int samples_per_pixel;
  int max_depth;
  T vfov;
  Vector3<T> look_from, look_at, v_up;
};

template <std::floating_point T> struct Data {
  Camera<T> camera;
  std::vector<Vector3<T>> positions;
  std::vector<Vector3<T>> normals;
  std::vector<Triangle> triangles;
  std::vector<Material<T>> materials;
  std::vector<Node<T>> nodes;
  std::vector<std::uint32_t> indexes;
};

template <std::floating_point T>
[[nodiscard]] Data<T> load(const std::filesystem::path &project_root);

} // namespace real_scene
