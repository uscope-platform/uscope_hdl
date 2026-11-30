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

# What every SystemC testbench needs to be built. The CMakeLists.txt at the root of the repository includes it and
# adds the folder of every testbench, whose CMakeLists.txt only says what the test is made of:
#
#   sctb_add_test(my_module
#       SOURCES my_module_tb.cpp
#       TOP my_module_shim
#       RTL ${SCTB_COMPONENTS}/system/.../rtl/my_module.sv)
#
# It sets SCTB_COMPONENTS to the Components folder of the repository, for the paths of the RTL

include_guard(GLOBAL)

# the simulation is much faster with optimizations, which a configure without a build type does not have
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

set(SCTB_COMPONENTS ${CMAKE_CURRENT_LIST_DIR}/../../Components)
get_filename_component(SCTB_COMPONENTS ${SCTB_COMPONENTS} ABSOLUTE)

# VERILATOR_ROOT, which the installation of Verilator sets, is where find_package looks for it
if(POLICY CMP0144)
    cmake_policy(SET CMP0144 NEW)
endif()
find_package(verilator REQUIRED)
if(NOT TARGET sctb)
    add_subdirectory(${CMAKE_CURRENT_LIST_DIR}/.. sctb)
endif()

# the tracer writes FST through lz4, which Verilator links by name
find_path(SCTB_TEST_LZ4_INCLUDE_DIR lz4.h REQUIRED)
find_library(SCTB_TEST_LZ4_LIBRARY lz4 REQUIRED)
get_filename_component(SCTB_TEST_LZ4_LIBRARY_DIR ${SCTB_TEST_LZ4_LIBRARY} DIRECTORY)

# sctb_add_test(<target>
#     SOURCES <the C++ files of the testbench>
#     TOP <the shim, the top module>
#     RTL <the SystemVerilog files of the device>
#     [SHIM <the file of the shim, by default <TOP>.sv next to the CMakeLists.txt>]
#     [INCLUDES <folders for the C++ headers>]
#     [LIBRARIES <more libraries the test links>]
#     [VERILATOR_ARGS <more arguments for Verilator, for example -G parameters>])
#
# Builds the executable <target>: the testbench, linked with sctb, and the device verilated with FST tracing. The
# interfaces come from interfaces_no_timing.sv, which is interfaces.sv without the tasks that need the timing support
# of Verilator. The target names have to be unique in the whole repository, the executable is ./build/<target> and
# it is also a test of ctest, run with its default number of vectors
function(sctb_add_test TARGET)
    cmake_parse_arguments(PARSE_ARGV 1 TEST "" "TOP;SHIM" "SOURCES;RTL;INCLUDES;LIBRARIES;VERILATOR_ARGS")
    if(NOT TEST_TOP)
        message(FATAL_ERROR "sctb_add_test(${TARGET}): TOP is missing")
    endif()
    if(NOT TEST_SHIM)
        set(TEST_SHIM ${CMAKE_CURRENT_SOURCE_DIR}/${TEST_TOP}.sv)
    endif()

    add_executable(${TARGET} ${TEST_SOURCES})
    target_link_libraries(${TARGET} PRIVATE sctb ${TEST_LIBRARIES})
    target_include_directories(${TARGET} PRIVATE ${TEST_INCLUDES} ${SCTB_TEST_LZ4_INCLUDE_DIR})
    target_link_directories(${TARGET} PRIVATE ${SCTB_TEST_LZ4_LIBRARY_DIR})

    verilate(${TARGET} SYSTEMC
        TOP_MODULE ${TEST_TOP}
        PREFIX V${TEST_TOP}
        TRACE_FST
        SOURCES
            ${SCTB_COMPONENTS}/Common/interfaces_no_timing.sv
            ${TEST_RTL}
            ${TEST_SHIM}
        VERILATOR_ARGS --no-timing -Wno-fatal -Wno-lint -Wno-style ${TEST_VERILATOR_ARGS})

    # Verilator adds -lz, -llz4 and -lpthread to the target more than once, and the linker warns about each repeat
    get_target_property(LINKED_LIBRARIES ${TARGET} LINK_LIBRARIES)
    list(REMOVE_DUPLICATES LINKED_LIBRARIES)
    set_target_properties(${TARGET} PROPERTIES LINK_LIBRARIES "${LINKED_LIBRARIES}")

    set_target_properties(${TARGET} PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR})
    add_test(NAME ${TARGET} COMMAND ${TARGET})
endfunction()
