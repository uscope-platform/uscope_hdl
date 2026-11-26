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

# cmake -S . -B build && cmake --build build && ./build/test [number of vectors]
# and the same for ./build/test_input, ./build/test_outputs and ./build/test_both
cmake_minimum_required(VERSION 3.20)

project(axil_crossbar_simplified_tb CXX)

set(COMPONENTS ${CMAKE_CURRENT_LIST_DIR}/../../../../..)

find_package(verilator REQUIRED)
add_subdirectory(${COMPONENTS}/../systemc sctb)

# the same test once for each value of REGISTERED of the crossbar: ./build/test with "NONE", ./build/test_input,
# ./build/test_outputs and ./build/test_both
set(TESTS test test_input test_outputs test_both)
set(REGISTERED_test NONE)
set(REGISTERED_test_input INPUT)
set(REGISTERED_test_outputs OUTPUTS)
set(REGISTERED_test_both BOTH)

# interfaces_no_timing.sv is interfaces.sv without the tasks that need the timing support of Verilator
set(RTL_SOURCES
    ${COMPONENTS}/Common/interfaces_no_timing.sv
    ${COMPONENTS}/system/axi_lite/skid_buffer/rtl/axil_skid_buffer.sv
    ${COMPONENTS}/system/axi_lite/register_slice/rtl/axil_register_slice.sv
    ${CMAKE_CURRENT_LIST_DIR}/../../rtl/axil_crossbar_simplified.sv
    ${CMAKE_CURRENT_LIST_DIR}/axil_crossbar_simplified_shim.sv)

foreach(TEST ${TESTS})
    add_executable(${TEST} axil_crossbar_simplified_tb.cpp)
    target_link_libraries(${TEST} PRIVATE sctb)
    verilate(${TEST} SYSTEMC
        TOP_MODULE axil_crossbar_simplified_shim
        PREFIX Vaxil_crossbar_simplified_shim
        TRACE_FST
        SOURCES ${RTL_SOURCES}
        VERILATOR_ARGS --no-timing -Wno-fatal -Wno-lint -Wno-style "-GREGISTERED=\"${REGISTERED_${TEST}}\"")
endforeach()

# the tracer writes FST through lz4, which Verilator links by name
find_path(LZ4_INCLUDE_DIR lz4.h REQUIRED)
find_library(LZ4_LIBRARY lz4 REQUIRED)
get_filename_component(LZ4_LIBRARY_DIR ${LZ4_LIBRARY} DIRECTORY)
foreach(TEST ${TESTS})
    target_include_directories(${TEST} PRIVATE ${LZ4_INCLUDE_DIR})
    target_link_directories(${TEST} PRIVATE ${LZ4_LIBRARY_DIR})

    # Verilator adds -lz, -llz4 and -lpthread to the target more than once, and the linker warns about each repeat
    get_target_property(TEST_LIBRARIES ${TEST} LINK_LIBRARIES)
    list(REMOVE_DUPLICATES TEST_LIBRARIES)
    set_target_properties(${TEST} PROPERTIES LINK_LIBRARIES "${TEST_LIBRARIES}")
endforeach()
