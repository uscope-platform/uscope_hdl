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
#   cmake -S <repository> -B build && cmake --build build --target axil_arbiter && ./build/axil_arbiter [number of vectors per master]
#   and the same for axil_arbiter_registered

# the same test with the crossbar behind the arbiter passing straight through, axil_arbiter, and with all its register
# stages, axil_arbiter_registered
set(REGISTERED_axil_arbiter NONE)
set(REGISTERED_axil_arbiter_registered BOTH)

foreach(TEST axil_arbiter axil_arbiter_registered)
    sctb_add_test(${TEST}
        SOURCES axil_arbiter_tb.cpp
        TOP axil_arbiter_shim
        RTL
            ${SCTB_COMPONENTS}/system/axi_lite/skid_buffer/rtl/axil_skid_buffer.sv
            ${SCTB_COMPONENTS}/system/axi_lite/register_slice/rtl/axil_register_slice.sv
            ${SCTB_COMPONENTS}/system/axi_lite/crossbar/rtl/axil_crossbar_simplified.sv
            ${SCTB_COMPONENTS}/system/axi_lite/arbiter/rtl/axil_arbiter.sv
        VERILATOR_ARGS "-GREGISTERED=\"${REGISTERED_${TEST}}\"")
endforeach()
