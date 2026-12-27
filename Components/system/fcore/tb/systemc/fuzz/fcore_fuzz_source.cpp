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

#include "fcore_fuzz_source.hpp"

#include <random>
#include <bit>
#include <optional>
#include <stdexcept>
#include <type_traits>
#include <variant>

#include <spdlog/spdlog.h>

#include "fcore_dis.hpp"
#include "frontend/binary_loader.hpp"
#include "fuzzer/fuzzer.hpp"

namespace {

    constexpr uint32_t registers = 64;

    int register_of(const std::shared_ptr<fcore::variable> &operand) {
        if(operand == nullptr || operand->is_constant() || operand->is_flag()) return -1;
        return static_cast<int>(operand->get_value().first);
    }

    // adds an operand an instruction reads, a register or a cell of the common io. The flags are not registers
    void add_source(fuzz_instruction &instruction, const std::shared_ptr<fcore::variable> &operand) {
        if(operand != nullptr && operand->is_flag()) return;
        instruction.sources.push_back(static_cast<uint32_t>(register_of(operand)));
        instruction.common.push_back(operand != nullptr && !operand->is_constant() && operand->get_value().second);
    }

    // the instructions of the image, in program order, with the registers they write and read
    std::vector<fuzz_instruction> decode(const std::vector<uint32_t> &image, std::string &error) {
        std::vector<fuzz_instruction> result;
        fcore::binary_loader loader;
        if(auto loaded = loader.load_program(image); !loaded) {
            error = "decoding the image: " + loaded.error().what();
            return result;
        }
        for(fcore::instruction_variant instruction : loader.get_program_stream()){
            fuzz_instruction decoded;
            decoded.text = instruction.to_string();
            decoded.opcode = fcore::fcore_string_map[fcore::fcore_opcodes[instruction.get_opcode()]];
            std::visit([&](auto &&content) {
                using type = std::decay_t<decltype(content)>;
                if constexpr (std::is_same_v<type, fcore::register_instruction>) {
                    add_source(decoded, content.get_operand_a());
                    add_source(decoded, content.get_operand_b());
                    decoded.destination = register_of(content.get_destination());
                } else if constexpr (std::is_same_v<type, fcore::ternary_instruction>) {
                    add_source(decoded, content.get_operand_a());
                    add_source(decoded, content.get_operand_b());
                    add_source(decoded, content.get_operand_c());
                    decoded.destination = register_of(content.get_destination());
                } else if constexpr (std::is_same_v<type, fcore::conversion_instruction>) {
                    add_source(decoded, content.get_source());
                    decoded.destination = register_of(content.get_destination());
                } else if constexpr (std::is_same_v<type, fcore::load_constant_instruction>) {
                    decoded.destination = register_of(content.get_destination());
                }
            }, instruction.get_content());
            result.push_back(decoded);
        }
        return result;
    }

    fuzzing_package package_of(const std::vector<uint32_t> &image, const std::vector<std::map<uint32_t, uint32_t>> &inputs,
                               const std::map<uint32_t, uint32_t> &common_io) {
        fuzzing_package package;
        package.binary = image;
        for(const auto &[cell, value] : common_io) package.common_io[cell] = std::bit_cast<float>(value);
        package.n_channels = static_cast<uint8_t>(inputs.size());
        // the toolchain wants a value of every channel for each register, the ones a channel does not list are 0
        for(size_t channel = 0; channel < inputs.size(); channel++){
            for(const auto &[reg, value] : inputs[channel]){
                auto &values = package.inputs[reg];
                values.resize(inputs.size(), 0.0f);
                values[channel] = std::bit_cast<float>(value);
            }
        }
        return package;
    }

    // the inputs of a package, channel by channel
    std::vector<std::map<uint32_t, uint32_t>> inputs_of(const fuzzing_package &package) {
        std::vector<std::map<uint32_t, uint32_t>> inputs(package.n_channels);
        for(const auto &[reg, values] : package.inputs){
            for(size_t channel = 0; channel < inputs.size(); channel++){
                inputs[channel][reg] = std::bit_cast<uint32_t>(values.size() == 1 ? values.front() : values[channel]);
            }
        }
        return inputs;
    }

    // Steps the emulator through the program, one channel after the other: the values of the operands of each instruction
    // when it is issued, and the results it writes to the registers, with the instruction each one comes from, in the
    // order it writes them
    std::string trace(const fuzzing_package &package, fuzz_case &result) {
        std::vector<std::vector<uint32_t>> memory(package.n_channels, std::vector<uint32_t>(registers, 0));
        for(size_t channel = 0; channel < memory.size(); channel++){
            for(const auto &[reg, value] : result.inputs[channel]) memory[channel][reg] = value;
        }
        for(fuzz_instruction &instruction : result.instructions) instruction.source_values.assign(memory.size(), {});
        result.emulator_writes.clear();
        result.emulator_flag_writes.clear();
        // the one being stepped through
        uint32_t channel = 0;

        auto record = [&](const fcore::debug_checkpoint &checkpoint) {
            for(const fcore::emulator_writeback &write : checkpoint.writebacks) {
                result.emulator_writes.push_back({write.instruction, write.destination, write.data, channel});
            }
            for(const fcore::emulator_writeback &write : checkpoint.flag_writebacks) {
                result.emulator_flag_writes.push_back({write.instruction, write.destination, write.data, channel});
            }
            for(uint32_t reg = 0; reg < registers && reg < checkpoint.memory_view.size(); reg++) memory[channel][reg] = checkpoint.memory_view[reg];
        };
        auto operands = [&](size_t index) {
            if(index >= result.instructions.size()) return;
            fuzz_instruction &instruction = result.instructions[index];
            std::vector<uint32_t> &values = instruction.source_values[channel];
            values.clear();
            for(size_t i = 0; i < instruction.sources.size(); i++){
                const uint32_t reg = instruction.sources[i];
                if(instruction.common[i]) {
                    const auto cell = result.common_io.find(reg);
                    values.push_back(cell == result.common_io.end() ? 0 : cell->second);
                } else {
                    values.push_back(reg < registers ? memory[channel][reg] : 0);
                }
            }
        };

        fcore::emulator_v2::emulator_manager emulator;
        if(auto set = emulator.set_fuzz_package("fuzz_core", package); !set) return "tracing: " + set.error().what();
        operands(0);
        // a breakpoint is not taken on the instruction a run starts from, so the first stop is after the first instruction
        if(auto added = emulator.add_breakpoint("fuzz_core", 1); !added) return "tracing: " + added.error().what();
        auto first = emulator.emulate();
        if(!first) return "tracing: " + first.error().what();
        if(first.value().has_value()) {
            fcore::debug_checkpoint checkpoint = first.value().value();
            while(true){
                record(checkpoint);
                if(checkpoint.status == "complete") break;
                if(checkpoint.completed_round) {
                    channel++;
                    operands(0);
                } else {
                    operands(checkpoint.breakpoint);
                }
                auto stepped = emulator.step_over();
                if(!stepped) return "tracing: " + stepped.error().what();
                checkpoint = stepped.value();
            }
        }
        return {};
    }

    // the registers of each channel at the end of the program, as the fuzzer of the toolchain emulates it
    std::string emulate(const fuzzing_package &package, std::vector<std::vector<uint32_t>> &expected) {
        fcore::emulator_v2::emulator_manager emulator;
        if(auto set = emulator.set_fuzz_package("fuzz_core", package); !set) return set.error().what();
        if(auto emulated = emulator.emulate(); !emulated) return emulated.error().what();
        expected.clear();
        for(uint32_t channel = 0; channel < package.n_channels; channel++){
            auto memory = emulator.dump_memory("fuzz_core", channel);
            if(!memory) return memory.error().what();
            expected.push_back(std::move(memory).value());
        }
        return {};
    }

    // what the emulator leaves in the registers, the instructions, and how the emulator gets there
    void analyse_into(const fuzzing_package &package, fuzz_case &result) {
        result.error = emulate(package, result.expected);
        if(!result.error.empty()) return;
        result.instructions = decode(package.binary, result.error);
        if(!result.error.empty()) return;
        result.error = trace(package, result);
    }

}

struct fuzz_source::state {
    // a program is compiled for a number of channels, so there is a generator for each number that can be picked
    std::vector<fcore::fuzzer> generators;
    std::mt19937 picker;
};

fuzz_source::fuzz_source(const fuzz_settings &settings) : fuzzer_state(std::make_unique<state>()) {
    fuzzer_config config;
    config.rng_seed = settings.seed;
    config.rng_float_params = {125, 20};
    config.min_program_size = static_cast<uint8_t>(settings.min_program_size);
    config.max_program_size = static_cast<uint16_t>(settings.max_program_size);
    config.active_regs = static_cast<uint8_t>(settings.active_registers);
    config.min_inputs = static_cast<uint8_t>(settings.min_inputs);
    config.max_inputs = static_cast<uint8_t>(settings.max_inputs);
    config.common_io = settings.common_io;
    if(settings.quiet) spdlog::set_level(spdlog::level::off);
    const uint32_t first = settings.channels == 0 ? 1 : settings.channels;
    const uint32_t last = settings.channels == 0 ? settings.max_channels : settings.channels;
    for(uint32_t channels = first; channels <= last; channels++){
        config.n_channels = static_cast<uint8_t>(channels);
        // each one makes programs of its own, with seeds far from the ones the jobs of a run have
        config.rng_seed = settings.seed + (channels - first) * 1000003;
        auto created = fcore::fuzzer::create(config);
        if(!created) throw std::runtime_error(created.error().what());
        fuzzer_state->generators.push_back(std::move(created).value());
    }
    fuzzer_state->picker.seed(settings.seed);
}

fuzz_source::~fuzz_source() = default;

fuzz_case fuzz_source::next() {
    fuzz_case result;
    const size_t picked = fuzzer_state->picker() % fuzzer_state->generators.size();
    const fuzzing_package package = fuzzer_state->generators[picked].generate_binary();
    result.image = package.binary;
    result.inputs = inputs_of(package);
    for(const auto &[cell, value] : package.common_io) result.common_io[cell] = std::bit_cast<uint32_t>(value);
    result.reference = package.reference;
    analyse_into(package, result);
    return result;
}

fuzz_case fuzz_source::analyse(const std::vector<uint32_t> &image, const std::vector<std::map<uint32_t, uint32_t>> &inputs,
                               const std::map<uint32_t, uint32_t> &common_io) {
    fuzz_case result;
    result.image = image;
    result.inputs = inputs;
    result.common_io = common_io;
    analyse_into(package_of(image, inputs, common_io), result);
    return result;
}

std::string fuzz_source::disassemble(const std::vector<uint32_t> &image) {
    fcore::fcore_dis disassembler(image);
    if(const auto &failure = disassembler.get_error(); failure.has_value()) return "the image can not be disassembled: " + failure->what();
    return disassembler.get_disassembled_program_text();
}

std::vector<latency_probe> fuzz_source::latency_probes() {
    using namespace fcore;
    const std::vector<opcode_table_t> opcodes = {
        opcode_ldc, opcode_itf, opcode_fti, opcode_not, opcode_rec, opcode_abs, opcode_popcnt, opcode_xor, opcode_add, opcode_sub,
        opcode_mul, opcode_bgt, opcode_ble, opcode_beq, opcode_bne, opcode_and, opcode_or, opcode_satp, opcode_satn, opcode_bset,
        opcode_bsel, opcode_csel, opcode_lflag
    };
    auto reg = [](const std::string &name) {return std::make_shared<variable>(name);};
    auto flag = [] {
        auto f4 = std::make_shared<variable>("f4");
        f4->set_flag(4);
        return f4;
    };
    // the result of the instruction comes out long before the nops are over
    constexpr int nops = 24;

    std::vector<latency_probe> probes;
    for(opcode_table_t opcode : opcodes){
        instruction_stream program;
        switch(fcore_op_types[opcode]){
            case isa_register_instruction: {
                // lflag only reads and writes flags
                if(opcode == opcode_lflag) {
                    register_instruction combination(opcode, flag(), flag(), flag());
                    combination.set_truth_table(0b0110);
                    program.push_back(instruction_variant(combination));
                    break;
                }
                // a comparison writes a flag
                const bool compares = opcode == opcode_bgt || opcode == opcode_ble || opcode == opcode_beq || opcode == opcode_bne;
                program.push_back(instruction_variant(register_instruction(opcode, reg("r1"), reg("r2"), compares ? flag() : reg("r4"))));
                break;
            }
            case isa_conversion_instruction:
                program.push_back(instruction_variant(conversion_instruction(opcode, reg("r1"), reg("r4"))));
                break;
            case isa_load_constant_instruction:
                program.push_back(instruction_variant(load_constant_instruction(opcode, reg("r4"), std::make_shared<variable>("constant", 2.5f))));
                break;
            case isa_ternary_instruction:
                // the first operand of a ternary instruction is a flag
                program.push_back(instruction_variant(ternary_instruction(opcode, flag(), reg("r1"), reg("r2"), reg("r4"))));
                break;
            default:
                continue;
        }
        for(int i = 0; i < nops; i++) program.push_back(instruction_variant(independent_instruction(opcode_nop)));
        program.push_back(instruction_variant(independent_instruction(opcode_stop)));

        std::map<std::string, std::vector<uint32_t>> dma_map;
        auto allocation = std::make_shared<std::map<std::string, std::vector<io_map_entry>>>();
        binary_generator writer;
        writer.process_stream(program, dma_map, allocation, false);

        latency_probe probe;
        probe.opcode = fcore_string_map[fcore_opcodes[opcode]];
        probe.binary_opcode = fcore_opcodes[opcode];
        probe.image = writer.generate_hex(false);
        probe.table_latency = fcore_execution_latencies[opcode];
        probes.push_back(probe);
    }
    return probes;
}
