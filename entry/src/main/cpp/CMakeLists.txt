cmake_minimum_required(VERSION 3.5.0)
project(splitlens)

add_library(splitlens SHARED napi_init.cpp compositor.cpp pixel_conversion.cpp tests/gpu_test_runner.cpp)
set_source_files_properties(pixel_conversion.cpp PROPERTIES COMPILE_OPTIONS "-O2")
target_include_directories(splitlens PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_features(splitlens PRIVATE cxx_std_17)
target_compile_options(splitlens PRIVATE -Wall -Wextra -Werror -Wno-unused-command-line-argument -fexceptions)
target_link_libraries(splitlens PUBLIC libace_napi.z.so libEGL.so libGLESv3.so
    libnative_image.so libnative_window.so libnative_buffer.so libhilog_ndk.z.so)

option(SPLITLENS_BUILD_TESTS "Build the offscreen device GPU test executable" OFF)
if(SPLITLENS_BUILD_TESTS)
    add_executable(splitlens_gpu_test tests/gpu_test.cpp tests/gpu_test_runner.cpp compositor.cpp pixel_conversion.cpp)
    target_include_directories(splitlens_gpu_test PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_compile_features(splitlens_gpu_test PRIVATE cxx_std_17)
    target_compile_options(splitlens_gpu_test PRIVATE -Wall -Wextra -Werror -Wno-unused-command-line-argument -fexceptions)
    target_link_libraries(splitlens_gpu_test PRIVATE libEGL.so libGLESv3.so
        libnative_image.so libnative_window.so libnative_buffer.so libhilog_ndk.z.so)
endif()
