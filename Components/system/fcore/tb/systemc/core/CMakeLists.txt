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
#   cmake -S <repository> -B build && cmake --build build --target fcore_core && ./build/fcore_core

include(${CMAKE_CURRENT_LIST_DIR}/../fcore_rtl.cmake)

sctb_add_test(fcore_core
    SOURCES fcore_core_tb.cpp
    TOP fcore_core_shim
    RTL ${FCORE_RTL}
    VERILATOR_ARGS ${FCORE_VERILATOR_ARGS})
