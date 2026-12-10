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

# Sets FCORE_TOOLCHAIN_SOURCE to the source folder of the fCore toolchain. The one given with
# -DFCORE_TOOLCHAIN_SOURCE=<folder>, or found by an earlier configuration, is used as long as the toolchain is there.
# Otherwise it is the first fCore_toolchain folder next to this repository or next to one of the folders it is in

set(FCORE_TOOLCHAIN_SOURCE "" CACHE PATH "the source folder of the fCore toolchain, found automatically when empty")
# a file only the toolchain has, to tell its folder from an empty or unrelated one
set(toolchain_marker includes/fuzzer/fuzzer.hpp)

if(NOT EXISTS "${FCORE_TOOLCHAIN_SOURCE}/${toolchain_marker}")
    set(found_toolchain "")
    set(directory "${CMAKE_SOURCE_DIR}")
    while(NOT found_toolchain)
        get_filename_component(parent "${directory}" DIRECTORY)
        if(parent STREQUAL directory)
            break()
        endif()
        set(directory "${parent}")
        if(EXISTS "${directory}/fCore_toolchain/${toolchain_marker}")
            set(found_toolchain "${directory}/fCore_toolchain")
        endif()
    endwhile()

    if(NOT found_toolchain)
        message(FATAL_ERROR "The fCore toolchain was not found in any fCore_toolchain folder above ${CMAKE_SOURCE_DIR}. "
                            "Give its folder with -DFCORE_TOOLCHAIN_SOURCE=<folder>")
    endif()
    if(FCORE_TOOLCHAIN_SOURCE)
        message(WARNING "There is no fCore toolchain in ${FCORE_TOOLCHAIN_SOURCE}, using ${found_toolchain}")
    endif()
    set(FCORE_TOOLCHAIN_SOURCE "${found_toolchain}" CACHE PATH "the source folder of the fCore toolchain, found automatically when empty" FORCE)
endif()
message(STATUS "fCore toolchain: ${FCORE_TOOLCHAIN_SOURCE}")
