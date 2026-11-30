cmake_minimum_required(VERSION 3.22.1)
project(undev_probe LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(undev_probe SHARED
    undev_probe.cpp
)

target_link_options(undev_probe PRIVATE
    "-Wl,-z,max-page-size=16384"
)

find_library(log-lib log)
target_link_libraries(undev_probe
    ${log-lib}
    dl
)
