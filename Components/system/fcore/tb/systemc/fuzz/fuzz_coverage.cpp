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

fuzz_coverage::fuzz_coverage(const std::vector<std::pair<std::string, int>> &opcodes) {
    for(const auto &[name, latency] : opcodes){
        indices[name] = latencies.size();
        latencies.push_back(latency);
    }

    following = all_bins.size();
    for(const auto &[first, first_latency] : opcodes){
        for(const auto &[second, second_latency] : opcodes){
            for(int distance = 1; distance <= max_distance; distance++){
                const bool same_cycle = first_latency == distance + second_latency;
                const bool inside_ldc = first == "ldc" && distance == 1;
                new_bin("following", second + " " + std::to_string(distance) + " cycles after " + first, !same_cycle && !inside_ldc);
            }
        }
    }
    reading = all_bins.size();
    for(const auto &first : opcodes){
        // ldc reads no register
        for(const auto &second : opcodes) if(second.first != "ldc") new_bin("reading a result", second.first + " reads " + first.first, true);
    }
    overwriting = all_bins.size();
    for(const auto &first : opcodes){
        for(const auto &second : opcodes){
            const bool waits = (second.first == "csel" || second.first == "bset") && first.first != "bset";
            new_bin("overwriting", second.first + " overwrites " + first.first, first.first != "ldc" && !waits);
        }
    }
    back_to_back = all_bins.size();
    for(const auto &[first, first_latency] : opcodes){
        for(const auto &[second, second_latency] : opcodes){
            // for the second result to come a cycle later, the two instructions would have to be issued in the same cycle,
            // or the second one in the cycle ldc leaves empty
            const bool same_cycle = second_latency == first_latency + 1;
            const bool inside_ldc = first == "ldc" && second_latency == first_latency;
            new_bin("writes back to back", second + " writes after " + first, !same_cycle && !inside_ldc);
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
            cycle++;
            continue;
        }
        const size_t opcode = found->second;
        const issued current = {opcode, cycle, cycle + latencies[opcode], instruction.destination};

        for(auto previous = instructions.rbegin(); previous != instructions.rend() && cycle - previous->cycle <= max_distance; ++previous){
            hit(following + (previous->opcode * opcodes + opcode) * max_distance + static_cast<size_t>(cycle - previous->cycle - 1));
        }
        for(uint32_t source : instruction.sources){
            const auto last = writer.find(static_cast<int>(source));
            if(last == writer.end() || opcode == ldc_index) continue;
            const issued &producer = instructions[last->second];
            if(cycle < producer.written || cycle - producer.written > 1) continue;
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
        cycle += instruction.opcode == "ldc" ? 2 : 1;
    }

    for(const auto &[written, opcode] : writes){
        const auto next = writes.find(written + 1);
        if(next != writes.end()) hit(back_to_back + opcode * opcodes + next->second);
    }
}
