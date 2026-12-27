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

# Built by the CMakeLists.txt at the root of the repository with FCORE_FUZZING, which also builds the fCore toolchain:
#   cmake -S <repository> -B build -DFCORE_FUZZING=ON
#   cmake --build build --target fcore_fuzz && ./build/fcore_fuzz [programs] [--seed=<n>] [--min-size=<n>] [--max-size=<n>]
#       [--jobs=<n>] [--db=<file>] [--store-all] [--verbose] [--replay=<program id> [--save-fst]] [--disassemble=<program id>] [--latencies]

include(${CMAKE_CURRENT_LIST_DIR}/../fcore_rtl.cmake)

# the fuzzer of the toolchain, behind a header with only standard types: the toolchain is C++23, SystemC is built for C++17
add_library(fcore_fuzz_source STATIC fcore_fuzz_source.cpp)
set_target_properties(fcore_fuzz_source PROPERTIES CXX_STANDARD 23 CXX_STANDARD_REQUIRED ON)
target_include_directories(fcore_fuzz_source PRIVATE ${FCORE_TOOLCHAIN_SOURCE}/includes)
target_link_libraries(fcore_fuzz_source PRIVATE fcore_fuzz_lib)

# the runs are stored in a SQLite database, with the commits of this repository and of the toolchain they were made from,
# as they were when the project was configured
find_package(SQLite3 REQUIRED)
execute_process(COMMAND git describe --always --dirty WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
                OUTPUT_VARIABLE HDL_VERSION OUTPUT_STRIP_TRAILING_WHITESPACE)
execute_process(COMMAND git describe --always --dirty WORKING_DIRECTORY ${FCORE_TOOLCHAIN_SOURCE}
                OUTPUT_VARIABLE TOOLCHAIN_VERSION OUTPUT_STRIP_TRAILING_WHITESPACE)

sctb_add_test(fcore_fuzz
    SOURCES fcore_fuzz_tb.cpp fuzz_store.cpp fuzz_coverage.cpp
    TOP fcore_fuzz_shim
    RTL ${FCORE_RTL}
    VERILATOR_ARGS ${FCORE_VERILATOR_ARGS}
    LIBRARIES fcore_fuzz_source SQLite::SQLite3)
target_compile_definitions(fcore_fuzz PRIVATE FCORE_FUZZ_HDL_VERSION="${HDL_VERSION}" FCORE_FUZZ_TOOLCHAIN_VERSION="${TOOLCHAIN_VERSION}")

# the hashes of the RTL and of the sources of the fuzzer, taken at every build, which the runs are stored with
set(rtl_files ${SCTB_COMPONENTS}/Common/interfaces_no_timing.sv ${FCORE_RTL})
set(fuzzer_files fcore_fuzz_shim.sv fcore_fuzz_source.cpp fcore_fuzz_source.hpp fcore_fuzz_tb.cpp
                 fuzz_coverage.cpp fuzz_coverage.hpp fuzz_store.cpp fuzz_store.hpp)
list(TRANSFORM fuzzer_files PREPEND ${CMAKE_CURRENT_SOURCE_DIR}/)
foreach(list rtl fuzzer)
    string(REPLACE ";" "\n" lines "${${list}_files}")
    file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/${list}_files.txt "${lines}\n")
endforeach()
add_custom_target(fcore_fuzz_version
    COMMAND ${CMAKE_COMMAND} -DOUTPUT=${CMAKE_CURRENT_BINARY_DIR}/fcore_fuzz_version.hpp
            -DRTL_LIST=${CMAKE_CURRENT_BINARY_DIR}/rtl_files.txt -DFUZZER_LIST=${CMAKE_CURRENT_BINARY_DIR}/fuzzer_files.txt
            -P ${CMAKE_CURRENT_SOURCE_DIR}/version.cmake
    BYPRODUCTS ${CMAKE_CURRENT_BINARY_DIR}/fcore_fuzz_version.hpp
    VERBATIM)
add_dependencies(fcore_fuzz fcore_fuzz_version)
target_include_directories(fcore_fuzz PRIVATE ${CMAKE_CURRENT_BINARY_DIR})
