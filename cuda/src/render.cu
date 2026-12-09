#include "render.h"

#include <cuda_check.h>

#include <cuda_runtime.h>

#include <cstddef>
#include <cstdint>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

__global__ void render(Camera<grid::Scalar> camera, Scene<grid::Scalar> scene, RGB8 *pixels,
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
  Color<grid::Scalar> color;
  if (!camera.render_pixel(x, y, scene, state, color)) {
    atomicAdd(failures, 1u);
    return;
  }
  pixels[pixel] = to_rgb8(color);
}

} // namespace

std::vector<RGB8> render_image(const Camera<grid::Scalar> &camera,
                               const GpuScene &scene) {
  const std::size_t pixel_count =
      static_cast<std::size_t>(camera.image_width) * camera.height();
  DeviceBuffer<RGB8> gpu_pixels(pixel_count);
  DeviceBuffer<unsigned int> gpu_failures(1);
  CUDA_CHECK(cudaMemset(gpu_failures.get(), 0, sizeof(unsigned int)));

  constexpr int threads = 128;
  const auto blocks =
      static_cast<unsigned int>((pixel_count + threads - 1) / threads);
  std::cerr << "Rendering " << camera.image_width << 'x' << camera.height()
            << " at " << camera.samples_per_pixel << " spp on GPU...\n";
  render<<<blocks, threads>>>(camera, scene.view(), gpu_pixels.get(),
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
  return pixels;
}
