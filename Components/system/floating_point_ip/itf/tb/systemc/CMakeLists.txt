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
#   cmake -S <repository> -B build && cmake --build build --target fp_itf_exhaustive && ./build/fp_itf_exhaustive
# every input, in parts: ./parallel_sim.sh fp_itf_exhaustive 0 <parts>
sctb_add_test(fp_itf_exhaustive
    SOURCES exhaustive.cpp
    TOP fp_itf_shim
    RTL ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_ISA.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/itf/rtl/fcore_itf.sv)

# the same for the fixed point numbers with 15 fractional bits, 16 bits wide
sctb_add_test(fp_itf_q015_exhaustive
    SOURCES exhaustive.cpp
    TOP fp_itf_shim
    RTL ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_ISA.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/itf/rtl/fcore_itf.sv
    VERILATOR_ARGS -GINPUT_WIDTH=16 -GFIXED_POINT_Q015=1)
target_compile_definitions(fp_itf_q015_exhaustive PRIVATE FP_ITF_Q015)
