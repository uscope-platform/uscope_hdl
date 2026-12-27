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
    /// how many channels the core runs each program on, 0 for a number picked for each one, up to max_channels
    uint32_t channels = 1;
    /// the channels the core is built for, MAX_CHANNELS of the shim
    uint32_t max_channels = 12;
    /// some of the operands are read from the common io instead of a register
    bool common_io = true;
    /// the log of the toolchain is off
    bool quiet = false;
};

/// An instruction of a program, in program order
struct fuzz_instruction {
    std::string text;
    std::string opcode;
    /// the register it writes, -1 for one that writes none
    int destination = -1;
    /// the registers it reads, and their values in the emulator when it is issued, for each channel
    std::vector<uint32_t> sources;
    std::vector<std::vector<uint32_t>> source_values;
    /// whether each of them is a cell of the common io, and not a register
    std::vector<bool> common;
};

/// A result the emulator wrote to a register, and the instruction it comes from
struct fuzz_writeback {
    uint32_t instruction;
    uint32_t reg;
    uint32_t value;
    uint32_t channel;
};

/// One program: the image of the instruction store, the values the registers and the common io have to hold when it
/// starts, and the registers that the emulator of the toolchain has at its end, both for each channel
struct fuzz_case {
    std::vector<uint32_t> image;
    /// the register and the raw bits of its value, the registers that are not listed are 0
    std::vector<std::map<uint32_t, uint32_t>> inputs;
    /// the cell of the common io and the raw bits of its value, empty for a program that does not use it
    std::map<uint32_t, uint32_t> common_io;
    std::vector<std::vector<uint32_t>> expected;
    /// the program as C, to report it
    std::string reference;
    /// the instructions of the program, decoded from the image
    std::vector<fuzz_instruction> instructions;
    /// the results the emulator wrote to the registers, in the order it wrote them: all of a channel, then the next
    std::vector<fuzz_writeback> emulator_writes;
    /// the same for the flags, reg is the number of the flag
    std::vector<fuzz_writeback> emulator_flag_writes;
    /// what went wrong when the toolchain could not make the case, empty otherwise
    std::string error;
};

/// A program of a single instruction followed by nops, to measure the latency of its unit on the core
struct latency_probe {
    std::string opcode;
    /// its opcode in the binary, which the decoder hands the ALU
    uint32_t binary_opcode;
    std::vector<uint32_t> image;
    /// the latency the toolchain uses for it, in instructions
    int table_latency;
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

    /// A program made from its image and inputs, for one read back from the database: everything but the reference is
    /// made again, the instructions and what the emulator does with them. It has as many channels as there are inputs
    static fuzz_case analyse(const std::vector<uint32_t> &image, const std::vector<std::map<uint32_t, uint32_t>> &inputs,
                             const std::map<uint32_t, uint32_t> &common_io);

    /// The program of an image as assembly, from the disassembler of the toolchain
    static std::string disassemble(const std::vector<uint32_t> &image);

    /// A probe for each opcode the fuzzer makes: it reads r1 and r2, and writes r4, or f4 for a comparison. A ternary instruction also reads f4, and lflag only uses f4
    static std::vector<latency_probe> latency_probes();

private:
    struct state;
    std::unique_ptr<state> fuzzer_state;
};

#endif //FCORE_FUZZ_SOURCE_HPP
