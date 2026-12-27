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

#ifndef FCORE_FUZZ_STORE_HPP
#define FCORE_FUZZ_STORE_HPP

// The SQLite database of the fuzzing runs: every run, and the programs of a run that did not pass, with what is needed to
// look at them again, so that a program can be inspected and run again on its own
//
//     runs         id, started, seed, programs, min_size, max_size, failed, hdl_version, toolchain_version, channels, rtl_hash, fuzzer_hash, registers, jobs
//     programs     id, run, number, outcome, cycles, image, expected, reference, channels
//     inputs       program, register, value, channel
//     common_io    program, cell, value
//     differences  program, register, core, emulator, channel
//     divergences  program, instruction, opcode, text, register, core, emulator, operands, channel, flag
//     labels       program, cause, origin_opcode, origin_distance
//     coverage     run, point, bin, hits
//     opcode_usage run, opcode, passed, failed
//
// coverage has every bin of fuzz_coverage.hpp for each run, with how many times its programs hit it. A run that picks
// the channels of each program has 0 as its channels, and its coverage points apart for each number of them.
// The report adds them up.
//
// The image and the expected registers are blobs of 32 bit words in the order of the machine, the expected registers
// of one channel after the other. A database from before the channels gets their columns when it is opened, with one
// channel for what is already in it. outcome is passed,
// diverged, hang, fault or emulator_error. A divergence is the first instruction, in program order, whose result differs
// between the core and the emulator: its index in the program (NULL when no instruction of the program writes the
// register), what the core and the emulator wrote (NULL for one that did not), and its operands in the emulator. Its
// label is the kind of the divergence, and, when the value the core wrote is the result of another instruction of the
// program, the opcode of that one and how many instructions it comes before (negative when it comes after).
// When flag is 1 the result that differs is written to a flag, and register is its number

#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <vector>

#include "fcore_fuzz_source.hpp"
#include "fuzz_coverage.hpp"

struct sqlite3;

/// A register that differs at the end of a program. Here and in a divergence, reg is its address in the register file:
/// 64 times the channel, plus the register
struct register_difference {
    uint32_t reg;
    uint32_t core;
    uint32_t emulator;
};

/// The first instruction whose result differs between the core and the emulator
struct program_divergence {
    /// its index in the program, -1 when no instruction of the program writes the register
    int64_t instruction = -1;
    std::string opcode;
    std::string text;
    uint32_t reg = 0;
    /// reg is a flag of the channel, and not a register
    bool flag = false;
    std::optional<uint32_t> core;
    std::optional<uint32_t> emulator;
    std::string operands;
    std::string cause;
    /// empty when the value of the core is not the result of another instruction
    std::string origin_opcode;
    std::optional<int64_t> origin_distance;
};

struct fuzz_run_info {
    uint32_t seed;
    int64_t programs;
    uint32_t min_size;
    uint32_t max_size;
    std::string hdl_version;
    std::string toolchain_version;
    uint32_t channels;
    std::string rtl_hash;
    std::string fuzzer_hash;
    uint32_t registers;
    uint32_t jobs;
};

/// A line of a report: how many programs of a run are of a kind, and the shortest of them to look at
struct report_line {
    std::string name;
    int64_t programs;
    int64_t example;
};

/// How much of a coverage point a run has hit, and a few of the bins it has not
struct coverage_line {
    std::string point;
    int64_t hit;
    int64_t bins;
    std::vector<std::string> missed;
};

/// The programs of a run that did not pass, grouped, and what all of them covered
struct run_report {
    /// by outcome
    std::vector<report_line> outcomes;
    /// by the number of channels
    std::vector<report_line> channels;
    /// by the opcode of the first instruction that diverges, the most frequent first
    std::vector<report_line> opcodes;
    /// by the cause of the divergence
    std::vector<report_line> causes;
    /// of the ones where the core wrote the result of another instruction: by the two opcodes, and by the distance
    /// between the two instructions, the ten most frequent of each
    std::vector<report_line> origins;
    std::vector<report_line> distances;
    std::vector<coverage_line> coverage;
};

/// How many of the programs of a run that have an opcode passed, and how many did not
struct opcode_usage_line {
    std::string opcode;
    int64_t passed = 0;
    int64_t failed = 0;
};

/// A program read back from the database
struct stored_program {
    int64_t id;
    int64_t run;
    int64_t number;
    uint32_t seed;
    std::string outcome;
    fuzz_case program;
};

class fuzz_store {
public:
    /// Opens the database, made with its tables if it does not exist. Throws std::runtime_error when SQLite fails
    explicit fuzz_store(const std::string &path);
    ~fuzz_store();
    fuzz_store(const fuzz_store &) = delete;
    fuzz_store &operator=(const fuzz_store &) = delete;

    /// A new run, whose id the programs are stored under
    int64_t begin_run(const fuzz_run_info &info);
    void finish_run(int64_t run, int64_t failed);

    /// A program of a run, with its outcome and the registers that differ. Returns its id
    int64_t store_program(int64_t run, int64_t number, const std::string &outcome, int64_t cycles, const fuzz_case &program,
                          const std::vector<register_difference> &differences, const std::optional<program_divergence> &divergence);

    /// Adds to the hits the run already has, as each of its jobs brings its own
    void add_coverage(int64_t run, const std::vector<coverage_bin> &bins);

    /// Adds to the counts the run already has, like the coverage
    void add_opcode_usage(int64_t run, const std::map<std::string, opcode_usage_line> &usage);

    /// The opcodes of the last run, the ones with the highest share of failing programs first
    std::vector<opcode_usage_line> opcode_usage();

    run_report summarise(int64_t run);

    /// Throws std::runtime_error when there is no program with this id
    stored_program load_program(int64_t id);

private:
    void execute(const std::string &sql);
    // adds a column to a table that does not have it
    void add_column(const std::string &table, const std::string &column, const std::string &type);
    [[noreturn]] void fail(const std::string &what);

    sqlite3 *database = nullptr;
};

#endif //FCORE_FUZZ_STORE_HPP
