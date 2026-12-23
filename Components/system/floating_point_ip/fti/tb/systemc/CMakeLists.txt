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
#   cmake -S <repository> -B build && cmake --build build --target fp_fti_exhaustive && ./build/fp_fti_exhaustive
# every input, in parts: ./parallel_sim.sh fp_fti_exhaustive 0 <parts>
sctb_add_test(fp_fti_exhaustive
    SOURCES exhaustive.cpp
    TOP fp_fti_shim
    RTL ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_ISA.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/fti/rtl/fp_fti.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/fti/rtl/fti_rounding_engine.sv)
