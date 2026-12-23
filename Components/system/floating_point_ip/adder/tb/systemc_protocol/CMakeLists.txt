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
#   cmake -S <repository> -B build && cmake --build build --target fp_add_protocol && ./build/fp_add_protocol [number of vectors]
# The shim and the model of the reference are the ones of the testbench of the results
sctb_add_test(fp_add_protocol
    SOURCES test.cpp
    TOP fp_add_shim
    SHIM ${CMAKE_CURRENT_LIST_DIR}/../systemc/fp_add_shim.sv
    INCLUDES ${CMAKE_CURRENT_LIST_DIR}/../systemc
    RTL ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_ISA.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/adder/rtl/fp_add.sv)
