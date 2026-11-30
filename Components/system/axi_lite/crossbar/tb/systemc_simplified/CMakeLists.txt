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
#   cmake -S <repository> -B build && cmake --build build --target axil_crossbar_simplified && ./build/axil_crossbar_simplified [number of vectors]
#   and the same for axil_crossbar_simplified_input, _outputs and _both

# the same test once for each value of REGISTERED of the crossbar: axil_crossbar_simplified with "NONE",
# axil_crossbar_simplified_input, axil_crossbar_simplified_outputs and axil_crossbar_simplified_both
set(REGISTERED_axil_crossbar_simplified NONE)
set(REGISTERED_axil_crossbar_simplified_input INPUT)
set(REGISTERED_axil_crossbar_simplified_outputs OUTPUTS)
set(REGISTERED_axil_crossbar_simplified_both BOTH)

foreach(TEST axil_crossbar_simplified axil_crossbar_simplified_input axil_crossbar_simplified_outputs axil_crossbar_simplified_both)
    sctb_add_test(${TEST}
        SOURCES axil_crossbar_simplified_tb.cpp
        TOP axil_crossbar_simplified_shim
        RTL
            ${SCTB_COMPONENTS}/system/axi_lite/skid_buffer/rtl/axil_skid_buffer.sv
            ${SCTB_COMPONENTS}/system/axi_lite/register_slice/rtl/axil_register_slice.sv
            ${SCTB_COMPONENTS}/system/axi_lite/crossbar/rtl/axil_crossbar_simplified.sv
        VERILATOR_ARGS "-GREGISTERED=\"${REGISTERED_${TEST}}\"")
endforeach()
