#include "../../grid/trial.h"
#include "gpu_scene.h"
#include "real_scene.h"

#include <camera.h>

namespace {
using grid::Scalar;
constexpr int threads = 128;
constexpr int max_bounces = 12; // create_real_scene's bounce limit

__device__ unsigned long long warp_sum(unsigned long long value) {
  for (int offset = 16; offset; offset /= 2)
    value += __shfl_down_sync(0xffffffffu, value, offset);
  return value;
}

__global__ void grid_render_kernel(Camera<Scalar> camera, Scene<Scalar> scene,
                                   Color<Scalar> *pixels, grid::Counts *totals,
                                   unsigned *stack_and_overflows) {
  const auto pixel = std::size_t(blockIdx.x) * blockDim.x + threadIdx.x;
  const auto count = std::size_t(camera.image_width) * camera.height();
  grid::Counts counts[max_bounces]{};
  unsigned stack_max = 0;
  bool overflow = false;
  if (pixel < count) {
    rng::State state(12345, pixel);
    Color<Scalar> color{};
    overflow = !camera.render_pixel(pixel % camera.image_width,
                                    pixel / camera.image_width, scene, state,
                                    color, counts, &stack_max);
    pixels[pixel] = overflow ? Color<Scalar>(0, 0, 0) : color;
  }
  // All lanes participate, including padding lanes in the last block.
  unsigned failures = __popc(__ballot_sync(0xffffffffu, overflow));
  for (int offset = 16; offset; offset /= 2) {
    const auto other = __shfl_down_sync(0xffffffffu, stack_max, offset);
    if (other > stack_max)
      stack_max = other;
  }
  const bool leader = threadIdx.x % 32 == 0;
  if (leader && stack_max)
    atomicMax(stack_and_overflows, stack_max);
  if (leader && failures)
    atomicAdd(stack_and_overflows + 1, failures);
  for (int i = 0; i < camera.max_depth; ++i) {
    const auto rays = warp_sum(counts[i].rays);
    const auto boxes = warp_sum(counts[i].box_tests);
    const auto triangles = warp_sum(counts[i].triangle_tests);
    if (leader && rays) {
      atomicAdd(&totals[i].rays, rays);
      atomicAdd(&totals[i].box_tests, boxes);
      atomicAdd(&totals[i].triangle_tests, triangles);
    }
  }
}

class Event {
public:
  cudaEvent_t handle{};
  Event() { CUDA_CHECK(cudaEventCreate(&handle)); }
  ~Event() { cudaEventDestroy(handle); }
  Event(const Event &) = delete;
  Event &operator=(const Event &) = delete;
};

void render(const Camera<Scalar> &camera, const GpuScene &scene,
            grid::Trial &result) {
  const auto count = std::size_t(camera.image_width) * camera.height();
  const auto blocks = static_cast<unsigned>((count + threads - 1) / threads);
  DeviceBuffer<Color<Scalar>> pixels(count);
  DeviceBuffer<grid::Counts> totals(camera.max_depth);
  DeviceBuffer<unsigned> stack(2);
  CUDA_CHECK(
      cudaMemset(totals.get(), 0, camera.max_depth * sizeof(grid::Counts)));
  CUDA_CHECK(cudaMemset(stack.get(), 0, 2 * sizeof(unsigned)));
  Event begin, end;
  CUDA_CHECK(cudaEventRecord(begin.handle));
  grid_render_kernel<<<blocks, threads>>>(camera, scene.view(), pixels.get(),
                                          totals.get(), stack.get());
  CUDA_CHECK(cudaGetLastError());
  CUDA_CHECK(cudaEventRecord(end.handle));
  CUDA_CHECK(cudaEventSynchronize(end.handle));
  float kernel_ms = 0;
  CUDA_CHECK(cudaEventElapsedTime(&kernel_ms, begin.handle, end.handle));
  result.render_ms = kernel_ms;

  std::vector<Color<Scalar>> host_pixels(count);
  result.bounces.resize(camera.max_depth);
  unsigned stack_data[2]{};
  const auto start = grid::Clock::now();
  CUDA_CHECK(cudaMemcpy(host_pixels.data(), pixels.get(),
                        count * sizeof(Color<Scalar>), cudaMemcpyDeviceToHost));
  CUDA_CHECK(cudaMemcpy(result.bounces.data(), totals.get(),
                        result.bounces.size() * sizeof(grid::Counts),
                        cudaMemcpyDeviceToHost));
  CUDA_CHECK(cudaMemcpy(stack_data, stack.get(), sizeof(stack_data),
                        cudaMemcpyDeviceToHost));
  result.readback_ms = grid::elapsed(start);
  result.stack_max = stack_data[0];
  result.overflow_pixels = stack_data[1];
  for (const auto &pixel : host_pixels)
    result.add_pixel(pixel);
}
} // namespace

int main(int argc, char **argv) {
  try {
    const auto options = grid::parse(argc, argv);
    grid::Trial result;
    real_scene::Timings timings;
    const auto data = real_scene::load(options.root, options.bvh, &timings);
    result.scene_ms = timings.scene_ms;
    result.prepare_ms = timings.prepare_ms;
    result.build_ms = timings.build_ms;
    result.export_ms = timings.export_ms;
    result.tree = grid::inspect_tree(data.nodes, data.indexes);
    result.tree.bytes = data.nodes.size() * sizeof(BVHNode<Scalar>) +
                        data.indexes.size() * sizeof(std::uint32_t);

    Camera<Scalar> camera;
    camera.aspect_ratio = data.camera.aspect_ratio;
    result.width = camera.image_width = options.width;
    result.samples = camera.samples_per_pixel = options.samples;
    camera.max_depth = data.camera.max_depth;
    if (camera.max_depth <= 0 || camera.max_depth > max_bounces)
      throw std::runtime_error(
          "Real scene bounce limit exceeds kernel counter capacity");
    camera.vfov = data.camera.vfov;
    const auto vector = [](real_scene::Vector3 v) {
      return vec3<Scalar>(Scalar(v.x), Scalar(v.y), Scalar(v.z));
    };
    camera.look_from = vector(data.camera.look_from);
    camera.look_at = vector(data.camera.look_at);
    camera.v_up = vector(data.camera.v_up);
    camera.initialize();
    result.height = camera.height();

    CUDA_CHECK(
        cudaFree(nullptr)); // initialize the CUDA context before timing upload
    const auto start = grid::Clock::now();
    const GpuScene scene(data);
    result.upload_ms = grid::elapsed(start);
    render(camera, scene, result);
    result.write();
    return 0;
  } catch (const std::exception &error) {
    std::cerr << "CUDA grid trial: " << error.what() << '\n';
    return 1;
  }
}
