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

# Built by the CMakeLists.txt at the root of the repository:
#   cmake -S <repository> -B build && cmake --build build --target fcore_multiplier && ./build/fcore_multiplier [number of vectors]
# Verilator defines VERILATOR, which makes fcore_multiplier_ip a model built from the conversion modules
# with FCORE_OWN_FP the wrapper is built on fCore's own fp_mul instead
include(${CMAKE_CURRENT_LIST_DIR}/../../../fcore_own_fp.cmake)

sctb_add_test(fcore_multiplier
    SOURCES test.cpp
    TOP fcore_multiplier_ip_shim
    INCLUDES ${CMAKE_CURRENT_LIST_DIR}/..
    RTL
        ${SCTB_COMPONENTS}/system/floating_point_ip/fp32_to_fp64/rtl/fp_fp32_to_fp64.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/fp64_to_fp32/rtl/fp_fp64_to_fp32.sv
        ${SCTB_COMPONENTS}/system/fcore/alu/ip/fcore_multiplier_ip.sv
        ${FCORE_OWN_FP_RTL}
    VERILATOR_ARGS ${FCORE_OWN_FP_VERILATOR_ARGS})
