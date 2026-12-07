cmake_minimum_required(VERSION 3.20)

project(raytracer_cuda LANGUAGES CXX CUDA)

set(CMAKE_CUDA_STANDARD 20)
set(CMAKE_CUDA_STANDARD_REQUIRED ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Compile CPU scene construction separately so CPU and GPU headers with the
# same names never appear in the same translation unit.
add_library(raytracer_cuda_scene STATIC src/scenes/real_scene.cpp)
target_include_directories(raytracer_cuda_scene PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src/host_include"
    "${CMAKE_CURRENT_SOURCE_DIR}/../include"
)
target_include_directories(raytracer_cuda_scene SYSTEM PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/pcg-cpp/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/happly"
)

add_executable(raytracer_cuda src/main.cu)
target_include_directories(raytracer_cuda PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/include"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/scenes"
)
target_link_libraries(raytracer_cuda PRIVATE raytracer_cuda_scene)
target_compile_definitions(raytracer_cuda PRIVATE
    RAYTRACER_PROJECT_ROOT="${CMAKE_CURRENT_SOURCE_DIR}/.."
)

include(CTest)
if(BUILD_TESTING)
    add_executable(raytracer_cuda_test_interval tests/test_interval.cu)
    target_include_directories(raytracer_cuda_test_interval PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME interval COMMAND raytracer_cuda_test_interval)

    add_executable(raytracer_cuda_test_utility tests/test_utility.cu)
    target_include_directories(raytracer_cuda_test_utility PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME utility COMMAND raytracer_cuda_test_utility)

    add_executable(raytracer_cuda_test_vec3 tests/test_vec3.cu)
    target_include_directories(raytracer_cuda_test_vec3 PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME vec3 COMMAND raytracer_cuda_test_vec3)

    add_executable(raytracer_cuda_test_ray tests/test_ray.cu)
    target_include_directories(raytracer_cuda_test_ray PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME ray COMMAND raytracer_cuda_test_ray)

    add_executable(raytracer_cuda_test_color tests/test_color.cu)
    target_include_directories(raytracer_cuda_test_color PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME color COMMAND raytracer_cuda_test_color)

    add_executable(raytracer_cuda_test_interactions tests/test_interactions.cu)
    target_include_directories(raytracer_cuda_test_interactions PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME interactions COMMAND raytracer_cuda_test_interactions)

    add_executable(raytracer_cuda_test_bound_box tests/test_bound_box.cu)
    target_include_directories(raytracer_cuda_test_bound_box PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME bound_box COMMAND raytracer_cuda_test_bound_box)

    add_executable(raytracer_cuda_test_material tests/test_material.cu)
    target_include_directories(raytracer_cuda_test_material PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME material COMMAND raytracer_cuda_test_material)

    add_executable(raytracer_cuda_test_mesh tests/test_mesh.cu)
    target_include_directories(raytracer_cuda_test_mesh PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME mesh COMMAND raytracer_cuda_test_mesh)

    add_executable(raytracer_cuda_test_triangle tests/test_triangle.cu)
    target_include_directories(raytracer_cuda_test_triangle PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME triangle COMMAND raytracer_cuda_test_triangle)

    add_executable(raytracer_cuda_test_bvh tests/test_bvh.cu)
    target_include_directories(raytracer_cuda_test_bvh PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME bvh COMMAND raytracer_cuda_test_bvh)

    add_executable(raytracer_cuda_test_scene tests/test_scene.cu)
    target_include_directories(raytracer_cuda_test_scene PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME scene COMMAND raytracer_cuda_test_scene)

    add_executable(raytracer_cuda_test_camera tests/test_camera.cu)
    target_include_directories(raytracer_cuda_test_camera PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    )
    add_test(NAME camera COMMAND raytracer_cuda_test_camera)
endif()
