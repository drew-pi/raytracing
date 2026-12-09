#include "gpu_scene.h"
#include "real_scene.h"

#include <cstdint>
#include <limits>
#include <stdexcept>
#include <vector>

template <std::floating_point T>
GpuScene<T>::GpuScene(const real_scene::Data<T> &data)
    : positions_(data.positions.size()), normals_(data.normals.size()),
      triangles_(data.triangles.size()), materials_(data.materials.size()),
      nodes_(data.nodes.size()), indexes_(data.indexes.size()),
      vertex_count_(0), triangle_count_(0), material_count_(0),
      node_count_(data.nodes.size()), index_count_(data.indexes.size()) {
  if (data.positions.size() >= std::numeric_limits<std::uint32_t>::max() ||
      data.triangles.size() >= std::numeric_limits<std::uint32_t>::max() ||
      data.materials.size() >= std::numeric_limits<std::uint32_t>::max())
    throw std::runtime_error("GPU scene exceeds 32-bit index limits");

  vertex_count_ = static_cast<std::uint32_t>(data.positions.size());
  triangle_count_ = static_cast<std::uint32_t>(data.triangles.size());
  material_count_ = static_cast<std::uint32_t>(data.materials.size());

  std::vector<point3<T>> positions;
  std::vector<vec3<T>> normals;
  std::vector<SceneTriangle> triangles;
  std::vector<Material<T>> materials;
  std::vector<BVHNode<T>> nodes;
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
          Material<T>::lambertian({m.albedo.x, m.albedo.y, m.albedo.z}));
      break;
    case real_scene::MaterialType::Dielectric:
      materials.push_back(Material<T>::dielectric(m.refractive_index));
      break;
    case real_scene::MaterialType::Metal:
      materials.push_back(
          Material<T>::metal({m.albedo.x, m.albedo.y, m.albedo.z}));
      break;
    }
  }
  for (const auto &n : data.nodes)
    nodes.push_back({BoundingBox<T>({n.minimum[0], n.maximum[0]},
                                    {n.minimum[1], n.maximum[1]},
                                    {n.minimum[2], n.maximum[2]}),
                     n.offset, n.primitive_count, n.split_axis});

  positions_.upload(positions);
  normals_.upload(normals);
  triangles_.upload(triangles);
  materials_.upload(materials);
  nodes_.upload(nodes);
  indexes_.upload(data.indexes);
}

template <std::floating_point T> Scene<T> GpuScene<T>::view() const noexcept {
  return {{positions_.get(), normals_.get(), triangles_.get(), vertex_count_,
           triangle_count_},
          materials_.get(),
          material_count_,
          {nodes_.get(), node_count_, indexes_.get(), index_count_}};
}

template class GpuScene<float>;
template class GpuScene<double>;
