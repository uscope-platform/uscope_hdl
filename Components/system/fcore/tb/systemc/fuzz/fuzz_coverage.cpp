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

#include "fuzz_coverage.hpp"

#include <algorithm>
#include <cstdlib>
#include <set>

fuzz_coverage::fuzz_coverage(const std::vector<std::pair<std::string, int>> &opcodes, int channels) : channels(channels) {
    for(const auto &[name, latency] : opcodes){
        indices[name] = latencies.size();
        latencies.push_back(latency);
    }

    // these write a flag, or nothing but flags, there is no register of theirs to be read or written again
    const std::set<std::string> no_register = {"bgt", "ble", "beq", "bne", "lflag"};

    following = all_bins.size();
    for(const auto &[first, first_latency] : opcodes){
        for(const auto &[second, second_latency] : opcodes){
            for(int distance = 1; distance <= max_distance; distance++){
                // each instruction writes a result for every channel, in as many cycles in a row
                const bool same_cycle = std::abs(distance * channels + second_latency - first_latency) < channels;
                const bool inside_ldc = channels <= 2 && first == "ldc" && distance == 1;
                const std::string unit = channels == 1 ? " cycles after " : " instructions after ";
                new_bin("following", second + " " + std::to_string(distance) + unit + first, !same_cycle && !inside_ldc);
            }
        }
    }
    reading = all_bins.size();
    for(const auto &first : opcodes){
        // ldc reads no register
        for(const auto &second : opcodes) {
            // lflag reads flags only, no register
            if(second.first != "ldc") new_bin("reading a result", second.first + " reads " + first.first, second.first != "lflag" && !no_register.count(first.first));
        }
    }
    overwriting = all_bins.size();
    for(const auto &[first, first_latency] : opcodes){
        for(const auto &[second, second_latency] : opcodes){
            const bool waits = second == "csel" || second == "bset";
            // there has to be a distance at which the first result is still on its way and the second one comes after it
            bool fits = false;
            for(int distance = 1; distance * channels < first_latency; distance++){
                if(distance * channels + second_latency - first_latency >= channels) fits = true;
            }
            const bool written = channels <= 2 && first == "ldc";
            const bool registers = !no_register.count(first) && !no_register.count(second);
            new_bin("overwriting", second + " overwrites " + first, registers && fits && !written && !waits);
        }
    }
    back_to_back = all_bins.size();
    for(const auto &[first, first_latency] : opcodes){
        for(const auto &[second, second_latency] : opcodes){
            // the second result starts as many cycles later as there are channels, which takes the two instructions to be
            // this many apart: a whole number, not none, and not the one ldc leaves empty
            const int cycles = first_latency + channels - second_latency;
            const bool apart = cycles != 0 && cycles % channels == 0;
            const bool inside_ldc = channels <= 2 && first == "ldc" && cycles == channels;
            const bool registers = !no_register.count(first) && !no_register.count(second);
            new_bin("writes back to back", second + " writes after " + first, registers && apart && !inside_ldc);
        }
    }
    common_io = all_bins.size();
    const std::set<std::string> one_operand = {"itf", "fti", "not", "rec", "abs", "popcnt"};
    for(const auto &opcode : opcodes){
        const std::string &name = opcode.first;
        for(int operand = 0; operand < max_operands; operand++){
            bool possible = operand < (one_operand.count(name) ? 1 : 2);
            if(name == "ldc" || name == "lflag") possible = false;
            new_bin("common io", name + " operand " + std::string(1, static_cast<char>('a' + operand)), possible);
        }
    }
}

void fuzz_coverage::new_bin(const std::string &point, const std::string &name, bool possible) {
    all_bins.push_back({point, name, 0});
    reachable.push_back(possible);
}

std::vector<coverage_bin> fuzz_coverage::bins() const {
    std::vector<coverage_bin> result;
    for(size_t i = 0; i < all_bins.size(); i++) if(reachable[i] || all_bins[i].hits > 0) result.push_back(all_bins[i]);
    return result;
}

void fuzz_coverage::add(const std::vector<fuzz_instruction> &program) {
    struct issued {
        size_t opcode;
        int64_t cycle;
        int64_t written;
        int destination;
    };
    std::vector<issued> instructions;
    // the last instruction that wrote each register
    std::map<int, size_t> writer;
    // the opcode of the result written in each cycle
    std::map<int64_t, size_t> writes;
    const size_t opcodes = latencies.size();
    // ldc is not a consumer, so the bins of the reads skip it
    const auto ldc = indices.find("ldc");
    const size_t ldc_index = ldc == indices.end() ? opcodes : ldc->second;
    const size_t consumers = opcodes - (ldc_index < opcodes ? 1 : 0);

    int64_t cycle = 0;
    for(const fuzz_instruction &instruction : program){
        if(instruction.opcode == "stop") break;
        const auto found = indices.find(instruction.opcode);
        if(found == indices.end()) {
            cycle += channels;
            continue;
        }
        const size_t opcode = found->second;
        const issued current = {opcode, cycle, cycle + latencies[opcode], instruction.destination};

        for(auto previous = instructions.rbegin(); previous != instructions.rend() && cycle - previous->cycle <= max_distance * channels; ++previous){
            const int64_t distance = (cycle - previous->cycle) / channels;
            hit(following + (previous->opcode * opcodes + opcode) * max_distance + static_cast<size_t>(distance - 1));
        }
        for(size_t i = 0; i < instruction.sources.size(); i++){
            if(instruction.common[i]) {
                hit(common_io + opcode * max_operands + i);
                continue;
            }
            const auto last = writer.find(static_cast<int>(instruction.sources[i]));
            if(last == writer.end() || opcode == ldc_index) continue;
            const issued &producer = instructions[last->second];
            // the cycles are the ones of channel 0, the others are the same distance apart
            if(cycle < producer.written || cycle - producer.written >= 2 * channels) continue;
            hit(reading + producer.opcode * consumers + opcode - (opcode > ldc_index ? 1 : 0));
        }
        // r0 is never written
        if(current.destination > 0) {
            const auto last = writer.find(current.destination);
            if(last != writer.end() && instructions[last->second].written > cycle) {
                hit(overwriting + instructions[last->second].opcode * opcodes + opcode);
            }
            writer[current.destination] = instructions.size();
            writes[current.written] = opcode;
        }
        instructions.push_back(current);
        cycle += instruction.opcode == "ldc" && channels <= 2 ? 2 * channels : channels;
    }

    for(const auto &[written, opcode] : writes){
        const auto next = writes.find(written + channels);
        if(next != writes.end()) hit(back_to_back + opcode * opcodes + next->second);
    }
}
