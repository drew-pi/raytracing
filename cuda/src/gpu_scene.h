#pragma once

#include <cuda_check.h>
#include <scene.h>

#include <cuda_runtime.h>

#include <concepts>
#include <cstddef>
#include <cstdint>
#include <limits>
#include <stdexcept>
#include <vector>

namespace real_scene {
template <std::floating_point T> struct Data;
}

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

template <std::floating_point T> class GpuScene {
public:
  explicit GpuScene(const real_scene::Data<T> &data);

  [[nodiscard]] Scene<T> view() const noexcept;

private:
  DeviceBuffer<point3<T>> positions_;
  DeviceBuffer<vec3<T>> normals_;
  DeviceBuffer<SceneTriangle> triangles_;
  DeviceBuffer<Material<T>> materials_;
  DeviceBuffer<BVHNode<T>> nodes_;
  DeviceBuffer<std::uint32_t> indexes_;
  std::uint32_t vertex_count_;
  std::uint32_t triangle_count_;
  std::uint32_t material_count_;
  std::size_t node_count_;
  std::size_t index_count_;
};
