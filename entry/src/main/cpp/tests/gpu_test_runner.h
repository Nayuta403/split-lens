#ifndef SPLIT_LENS_GPU_TEST_RUNNER_H
#define SPLIT_LENS_GPU_TEST_RUNNER_H
#include <string>
namespace splitlens {
// Call from a background test thread, never the compositor worker itself.
std::string RunGpuTests();
}
#endif
