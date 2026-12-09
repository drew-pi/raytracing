cmake_minimum_required(VERSION 3.20)

project(raytracer_cuda LANGUAGES CXX CUDA)

set(CMAKE_CUDA_STANDARD 20)
set(CMAKE_CUDA_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# CPU scene construction uses its own headers; it never compiles GPU headers.
add_library(raytracer_cuda_scene STATIC src/scenes/real_scene.cpp)
target_include_directories(raytracer_cuda_scene PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src/host_include"
    "${CMAKE_CURRENT_SOURCE_DIR}/../include"
)
target_include_directories(raytracer_cuda_scene SYSTEM PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/pcg-cpp/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/happly"
)

add_executable(raytracer_cuda
    src/main.cu
    src/gpu_scene.cu
    src/render.cu
)
target_include_directories(raytracer_cuda PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/scenes"
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
)
target_link_libraries(raytracer_cuda PRIVATE raytracer_cuda_scene)
target_compile_definitions(raytracer_cuda PRIVATE
    RAYTRACER_PROJECT_ROOT="${CMAKE_CURRENT_SOURCE_DIR}/.."
)

set(RAYTRACER_GRID_PRECISION "double" CACHE STRING "Grid render/build precision")
if(NOT RAYTRACER_GRID_PRECISION MATCHES "^(float|double)$")
    message(FATAL_ERROR "RAYTRACER_GRID_PRECISION must be float or double")
endif()
add_executable(raytracer_grid_cuda src/grid_trial.cu src/gpu_scene.cu)
target_include_directories(raytracer_grid_cuda PRIVATE include src/scenes src)
target_link_libraries(raytracer_grid_cuda PRIVATE raytracer_cuda_scene)
if(RAYTRACER_GRID_PRECISION STREQUAL "float")
    foreach(target IN ITEMS raytracer_cuda_scene raytracer_cuda raytracer_grid_cuda)
        target_compile_definitions(${target} PRIVATE RAYTRACER_GRID_FLOAT=1)
    endforeach()
endif()
