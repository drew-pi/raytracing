#include "real_scene.h"
#include "../../../grid/trial.h"

#include <bvh.h>
#include <material.h>
#include <mesh.h>

#include <cstdint>
#include <limits>
#include <memory>
#include <stdexcept>
#include <utility>
#include <vector>

#include "../../../cpu/src/scenes/real_scene.h"

namespace real_scene {
namespace {

Vector3 export_vector(const vec3<grid::Scalar> &v) { return {v.x(), v.y(), v.z()}; }

Material export_material(const ::Material<grid::Scalar> &material) {
  if (const auto *m = dynamic_cast<const Lambertian<grid::Scalar> *>(&material))
    return {MaterialType::Lambertian, export_vector(m->export_albedo()), 1.0};
  if (const auto *m = dynamic_cast<const Dielectric<grid::Scalar> *>(&material))
    return {MaterialType::Dielectric,
            {1.0, 1.0, 1.0},
            m->export_refractive_index()};
  if (const auto *m = dynamic_cast<const Metal<grid::Scalar> *>(&material))
    return {MaterialType::Metal, export_vector(m->export_albedo()), 1.0};
  throw std::runtime_error("real_scene: unsupported CPU material type");
}

} // namespace

Data load(const std::filesystem::path &project_root, BvhBuildOptions options,
          Timings *timings) {
  auto start = grid::Clock::now();
  auto [camera, meshes] = create_real_scene<grid::Scalar>(project_root);
  if (timings) timings->scene_ms = grid::elapsed(start);
  start = grid::Clock::now();
  Data result{};
  result.camera = {camera.aspect_ratio,
                   camera.image_width,
                   camera.samples_per_pixel,
                   camera.max_depth,
                   camera.vfov,
                   export_vector(camera.look_from),
                   export_vector(camera.look_at),
                   export_vector(camera.v_up)};

  std::vector<point3<grid::Scalar>> positions;
  std::vector<vec3<grid::Scalar>> normals;
  std::vector<SceneTriangle> triangles;
  for (auto &mesh : meshes) {
    if (positions.size() + mesh.vertex_count() >=
            std::numeric_limits<std::uint32_t>::max() ||
        result.materials.size() >= std::numeric_limits<std::uint32_t>::max())
      throw std::runtime_error("real_scene: GPU index limit exceeded");

    const auto vertex_offset = static_cast<std::uint32_t>(positions.size());
    const auto material_id =
        static_cast<std::uint32_t>(result.materials.size());
    mesh.append_positions(positions);
    mesh.append_normals(normals);
    mesh.append_triangles(triangles, vertex_offset, material_id);
    auto material = std::move(mesh).move_material();
    result.materials.push_back(export_material(*material));
  }

  if (triangles.empty() ||
      triangles.size() >= std::numeric_limits<std::uint32_t>::max())
    throw std::runtime_error("real_scene: invalid triangle count");

  // The BVH is constructed entirely on the CPU using the same algorithm as
  // the CPU renderer. Only its flattened traversal data is sent to CUDA.
  if (timings) timings->prepare_ms = grid::elapsed(start);
  start = grid::Clock::now();
  BVH<grid::Scalar> bvh(positions, triangles, options);
  if (timings) timings->build_ms = grid::elapsed(start);
  start = grid::Clock::now();
  result.positions.reserve(positions.size());
  result.normals.reserve(normals.size());
  result.triangles.reserve(triangles.size());
  result.nodes.reserve(bvh.export_nodes().size());

  for (const auto &v : positions)
    result.positions.push_back(export_vector(v));
  for (const auto &v : normals)
    result.normals.push_back(export_vector(v));
  for (const auto &triangle : triangles)
    result.triangles.push_back({triangle.vertices.v0, triangle.vertices.v1,
                                triangle.vertices.v2, triangle.material_id});
  for (const auto &node : bvh.export_nodes()) {
    const auto &box = node.box;
    result.nodes.push_back(
        {{box.x_axis().min(), box.y_axis().min(), box.z_axis().min()},
         {box.x_axis().max(), box.y_axis().max(), box.z_axis().max()},
         node.offset,
         node.primitive_count,
         node.split_axis});
  }
  result.indexes = bvh.export_indexes();
  if (timings) timings->export_ms = grid::elapsed(start);
  return result;
}

} // namespace real_scene
