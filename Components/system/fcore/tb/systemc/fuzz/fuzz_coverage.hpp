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

#ifndef FCORE_FUZZ_COVERAGE_HPP
#define FCORE_FUZZ_COVERAGE_HPP

// Which situations of the pipeline the programs of a run have put the core in. The cycle each instruction is issued in
// follows from the program (one each, two for ldc with its constant), and the one its result is written in from the
// latency of its unit
//
//     following             an opcode issued 1 to 9 cycles after another, for every pair
//     reading a result      an instruction reading the result of another as soon as it can, at most a cycle later
//     overwriting           an instruction issued while another is still going to write the same register
//     writes back to back   results of two instructions written in consecutive cycles
//
// The cases no program of the fuzzer can have are left out:
//   - the toolchain never lets two results be written in the same cycle, and nothing is issued in the second cycle of ldc
//   - the result of an ldc is written before the next instruction is issued, so it can not be overwritten while on its way
//   - csel and bset read the register they write (the fuzzer always makes csel do so), so they wait for whatever is
//     going to write it. Not for a bset: the toolchain does not stall for the register it writes

#include <cstdint>
#include <map>
#include <string>
#include <vector>

#include "fcore_fuzz_source.hpp"

struct coverage_bin {
    std::string point;
    std::string name;
    int64_t hits;
};

class fuzz_coverage {
public:
    /// The opcodes that are covered and their latencies in cycles
    explicit fuzz_coverage(const std::vector<std::pair<std::string, int>> &opcodes);

    /// A program that has run
    void add(const std::vector<fuzz_instruction> &program);

    /// Every bin a program can hit, the ones that were never hit too, and any other that was hit anyway
    std::vector<coverage_bin> bins() const;

private:
    static constexpr int max_distance = 9;

    void new_bin(const std::string &point, const std::string &name, bool possible);
    void hit(size_t bin) {all_bins[bin].hits++;}

    std::vector<coverage_bin> all_bins;
    std::vector<bool> reachable;
    std::map<std::string, size_t> indices;
    std::vector<int> latencies;
    // the index of the first bin of each point, which are laid out by the two opcodes
    size_t following = 0, reading = 0, overwriting = 0, back_to_back = 0;
};

#endif //FCORE_FUZZ_COVERAGE_HPP
