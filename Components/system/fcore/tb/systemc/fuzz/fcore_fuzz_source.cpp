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

#include <bit>
#include <optional>
#include <stdexcept>

#include <spdlog/spdlog.h>

#include "fuzzer/fuzzer.hpp"

struct fuzz_source::state {
    std::optional<fcore::fuzzer> generator;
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
    if(settings.quiet) spdlog::set_level(spdlog::level::off);
    auto created = fcore::fuzzer::create(config);
    if(!created) throw std::runtime_error(created.error().what());
    fuzzer_state->generator.emplace(std::move(created).value());
}

fuzz_source::~fuzz_source() = default;

fuzz_case fuzz_source::next() {
    fuzz_case result;
    const fuzzing_package package = fuzzer_state->generator->generate_binary();
    result.image = package.binary;
    for(const auto &[reg, value] : package.inputs) result.inputs[reg] = std::bit_cast<uint32_t>(value);
    result.reference = package.reference;
    auto emulated = fuzzer_state->generator->emulate(package);
    if(emulated) {
        result.expected = std::move(emulated).value();
    } else {
        result.error = emulated.error().what();
    }
    return result;
}
