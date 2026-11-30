cmake_minimum_required(VERSION 3.20)
project(winrecomp_macos LANGUAGES C CXX)

set(ZYDIS_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(ZYDIS_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(ZYDIS_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(ZYDIS_BUILD_MAN OFF CACHE BOOL "" FORCE)
set(ZYDIS_BUILD_DOXYGEN OFF CACHE BOOL "" FORCE)

get_filename_component(REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
if(NOT DEFINED ZYDIS_DIR)
    set(ZYDIS_DIR "${REPO_ROOT}/third_party/zydis")
endif()
add_subdirectory("${ZYDIS_DIR}" zydis_build)

set(WR_ROOT "${REPO_ROOT}/engine/tools/WindowsRecompTool-main")

add_executable(winrecomp
    ${WR_ROOT}/src/main.cpp
    ${WR_ROOT}/src/pe.cpp
    ${WR_ROOT}/src/resources.cpp
    ${WR_ROOT}/src/x86.cpp
    ${WR_ROOT}/src/cfg.cpp
    ${WR_ROOT}/src/lift.cpp
)
target_compile_features(winrecomp PRIVATE cxx_std_20)
target_include_directories(winrecomp PRIVATE ${WR_ROOT}/include ${WR_ROOT}/src)
target_link_libraries(winrecomp PRIVATE Zydis)
