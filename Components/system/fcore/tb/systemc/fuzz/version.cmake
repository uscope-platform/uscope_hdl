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

# Run by every build of the fuzzer: writes the header OUTPUT with a hash of the files listed in RTL_LIST and one of the
# files listed in FUZZER_LIST, a file name to a line. The header is only touched when a hash changes

set(content "#pragma once\n")
foreach(part RTL FUZZER)
    file(STRINGS "${${part}_LIST}" files)
    set(hashes "")
    foreach(path IN LISTS files)
        file(SHA256 "${path}" hash)
        get_filename_component(name "${path}" NAME)
        string(APPEND hashes "${name} ${hash}\n")
    endforeach()
    string(SHA256 hash "${hashes}")
    string(SUBSTRING "${hash}" 0 12 hash)
    string(APPEND content "#define FCORE_FUZZ_${part}_HASH \"${hash}\"\n")
endforeach()
file(CONFIGURE OUTPUT "${OUTPUT}" CONTENT "${content}" @ONLY)
