# Copyright 2026 Filippo Savi
# Author: Filippo Savi <filssavi@gmail.com>
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# The SystemC testbenches, built with sctb and Verilator:
#   cmake -S . -B build
#   cmake --build build --target axis_fifo && ./build/axis_fifo    one test
#   cmake --build build && ctest --test-dir build                 all of them
cmake_minimum_required(VERSION 3.20)
project(uscope_hdl_testbenches CXX)

enable_testing()
include(systemc/cmake/sctb.cmake)

add_subdirectory(Components/signal_chain/waveform_generator/tb/systemc)
add_subdirectory(Components/system/axi_full/axi_watchdog/tb/systemc)
add_subdirectory(Components/system/axi_lite/arbiter/tb/systemc)
add_subdirectory(Components/system/axi_lite/crossbar/tb/systemc)
add_subdirectory(Components/system/axi_lite/crossbar/tb/systemc_simplified)
add_subdirectory(Components/system/axi_stream/fifo/tb/systemc)
add_subdirectory(Components/system/fcore/alu/ip/tb/systemc/adder)
add_subdirectory(Components/system/fcore/alu/ip/tb/systemc/fti)
add_subdirectory(Components/system/fcore/alu/ip/tb/systemc/itf)
add_subdirectory(Components/system/fcore/alu/ip/tb/systemc/multiplier)
add_subdirectory(Components/system/fcore/alu/ip/tb/systemc/reciprocal)
add_subdirectory(Components/system/fcore/tb/systemc/core)
add_subdirectory(Components/system/floating_point_ip/adder/tb/systemc)
add_subdirectory(Components/system/floating_point_ip/adder/tb/systemc_protocol)
add_subdirectory(Components/system/floating_point_ip/multiplier/tb/systemc)
add_subdirectory(Components/system/floating_point_ip/reciprocal/tb/systemc)
add_subdirectory(Components/system/floating_point_ip/fti/tb/systemc)
add_subdirectory(Components/system/floating_point_ip/fp32_to_fp64/tb/systemc)
add_subdirectory(Components/system/floating_point_ip/fp64_to_fp32/tb/systemc)

# The fuzzing test of fCore builds the program generator and the emulator of the fCore toolchain as part of this project,
# from its source, which find_toolchain.cmake looks for. The dependencies of the toolchain come from Conan, installed
# for the build type of this build:
#   conan install <toolchain folder> --output-folder=build/conan -s build_type=Release --build=missing
#   cmake -S . -B build -DFCORE_FUZZING=ON -DCMAKE_BUILD_TYPE=Release
option(FCORE_FUZZING "build the fuzzing test of fCore, and the fCore toolchain it uses" OFF)
if(FCORE_FUZZING)
    include(Components/system/fcore/tb/systemc/fuzz/find_toolchain.cmake)
    set(FCORE_TOOLCHAIN_DEPENDENCIES ${CMAKE_BINARY_DIR}/conan CACHE PATH "the folder of the Conan files of the dependencies of the toolchain")
    if(NOT EXISTS "${FCORE_TOOLCHAIN_DEPENDENCIES}")
        message(FATAL_ERROR "The dependencies of the fCore toolchain are not in ${FCORE_TOOLCHAIN_DEPENDENCIES}, install them with:\n"
                            "  conan install ${FCORE_TOOLCHAIN_SOURCE} --output-folder=${FCORE_TOOLCHAIN_DEPENDENCIES} -s build_type=Release --build=missing\n")
    endif()
    list(APPEND CMAKE_PREFIX_PATH ${FCORE_TOOLCHAIN_DEPENDENCIES})
    set(CMAKE_FIND_PACKAGE_PREFER_CONFIG ON)
    add_subdirectory(${FCORE_TOOLCHAIN_SOURCE} fcore_toolchain EXCLUDE_FROM_ALL)
    add_subdirectory(Components/system/fcore/tb/systemc/fuzz)
endif()
