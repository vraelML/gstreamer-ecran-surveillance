cmake_minimum_required(VERSION 3.16)
project(monitor_sender LANGUAGES C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(GSTREAMER REQUIRED IMPORTED_TARGET gstreamer-1.0)

add_executable(monitor_sender src/monitor_sender.c)
target_compile_options(monitor_sender PRIVATE -Wall -Wextra)
target_link_libraries(monitor_sender PRIVATE PkgConfig::GSTREAMER)
