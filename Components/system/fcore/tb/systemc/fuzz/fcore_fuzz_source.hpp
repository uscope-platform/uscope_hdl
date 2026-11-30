//  Copyright 2026 University of Nottingham
//  Author: Filippo Savi <filssavi@gmail.com>
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.

#ifndef FCORE_FUZZ_SOURCE_HPP
#define FCORE_FUZZ_SOURCE_HPP

// The random programs of the fuzzer of the fCore toolchain, for the testbench. The toolchain is C++23 and SystemC is
// built for C++17, so this header has only standard types, and its source, which includes the toolchain, does not
// include SystemC

#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <vector>

struct fuzz_settings {
    uint32_t seed = 1;
    uint32_t min_program_size = 3;
    uint32_t max_program_size = 150;
    uint32_t active_registers = 9;
    uint32_t min_inputs = 1;
    uint32_t max_inputs = 5;
    /// the log of the toolchain is off
    bool quiet = false;
};

/// One program: the image of the instruction store, the values the registers have to hold when it starts, and the
/// registers of channel 0 that the emulator of the toolchain has at its end
struct fuzz_case {
    std::vector<uint32_t> image;
    /// the register and the raw bits of its value, the registers that are not listed are 0
    std::map<uint32_t, uint32_t> inputs;
    std::vector<uint32_t> expected;
    /// the program as C, to report it
    std::string reference;
    /// what went wrong when the toolchain could not make the case, empty otherwise
    std::string error;
};

class fuzz_source {
public:
    /// Throws std::runtime_error when the toolchain refuses the settings
    explicit fuzz_source(const fuzz_settings &settings);
    ~fuzz_source();
    fuzz_source(const fuzz_source &) = delete;
    fuzz_source &operator=(const fuzz_source &) = delete;

    /// The next program, and what the emulator says it leaves in the registers
    fuzz_case next();

private:
    struct state;
    std::unique_ptr<state> fuzzer_state;
};

#endif //FCORE_FUZZ_SOURCE_HPP
