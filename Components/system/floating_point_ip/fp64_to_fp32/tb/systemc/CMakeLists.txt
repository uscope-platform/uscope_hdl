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
#   cmake -S <repository> -B build && cmake --build build --target fp64_to_fp32 && ./build/fp64_to_fp32 [number of vectors]
sctb_add_test(fp64_to_fp32
    SOURCES test.cpp
    TOP fp_fp64_to_fp32_shim
    RTL ${SCTB_COMPONENTS}/system/floating_point_ip/fp64_to_fp32/rtl/fp_fp64_to_fp32.sv)
