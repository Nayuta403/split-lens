#include "gpu_test_runner.h"
#include <iostream>
int main()
{
    std::string report = splitlens::RunGpuTests();
    std::cout << report << std::endl;
    return report.find("\"failed\":0") != std::string::npos ? 0 : 1;
}
