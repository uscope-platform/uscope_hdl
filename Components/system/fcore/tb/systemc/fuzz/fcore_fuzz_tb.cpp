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

// Fuzzing testbench of fCore: random programs from the fuzzer of the fCore toolchain, each one run on the core and on
// the emulator of the toolchain, and the register files compared. A program is made of instructions on a few registers,
// some of which start with random values, and the toolchain puts in the stalls the pipeline needs, so a difference is a
// wrong result of the core, a stall the toolchain got wrong, or a difference between the emulator and the core.
//
// For each program the registers of channel 0 are cleared and given the inputs through the debug interface, the image
// is loaded through the AXI port of the instruction store, the core is run, and the registers are read back. A program
// that differs is printed as C, with the seed and its number, so that it can be made again.

#include <cstdint>
#include <cstring>
#include <exception>
#include <memory>
#include <string>
#include <vector>

#include "Vfcore_fuzz_shim.h"
#include "fcore_fuzz_source.hpp"
#include "sctb/testbench.hpp"

class fcore_fuzz_tb : public sctb::testbench<Vfcore_fuzz_shim> {
public:
    fcore_fuzz_tb(int argc, char *argv[]) : testbench(argc, argv, {{"programs", "how many random programs to run, 100 by default"}}) {
        dut.run(core_run);
        dut.done(core_done);
        dut.fault(core_fault);
        waveform.add("run", core_run);
        waveform.add("done", core_done);
        waveform.add("fault", core_fault);
        stages({"reset", "setup", "load", "run", "read_back"});
        settings.seed = static_cast<uint32_t>(opts.get_integer("seed", 1));
        settings.min_program_size = static_cast<uint32_t>(opts.get_integer("min-size", settings.min_program_size));
        settings.max_program_size = static_cast<uint32_t>(opts.get_integer("max-size", settings.max_program_size));
        // a program can not hang the test for more than its own limit
        timeout = sc_time(static_cast<double>(n_programs) * 200, SC_US);
    }

    void run() override {
        stage("reset");
        reset_dut(4, 10);

        try {
            source = std::make_unique<fuzz_source>(settings);
        } catch(const std::exception &failure) {
            error(sctb::format("the fuzzer refused the settings: %s", failure.what()));
            end_test();
            return;
        }

        sctb::progress progress(n_programs);
        for(int64_t index = 0; index < n_programs; index++){
            progress.update(index);
            const fuzz_case program = source->next();
            if(!program.error.empty()) {
                error(sctb::format("[program %lld] the emulator failed: %s", static_cast<long long>(index), program.error.c_str()));
                continue;
            }
            run_program(index, program);
        }
        progress.finish();
        sctb::reporter::instance().info(sctb::format("%lld programs, seed %u, %lld differed", static_cast<long long>(n_programs),
                                                     settings.seed, static_cast<long long>(failed_programs)));
        end_test();
    }

private:
    // the registers of channel 0, and the word address of the debug interface, the one after the instruction store
    static constexpr uint32_t registers = 64;
    static constexpr uint32_t debug_base = 4096;
    static constexpr int64_t max_run_cycles = 10000;

    void error(const std::string &message) {sctb::reporter::instance().error(message);}

    static float as_float(uint32_t bits) {
        float value;
        std::memcpy(&value, &bits, sizeof(value));
        return value;
    }

    void write_word(uint64_t word_address, uint32_t value, const char *what) {
        const sctb::axi_response response = master.write(word_address * 4, value);
        if(response != sctb::axi_response::okay) error(sctb::format("the write of %s was answered %s", what, sctb::to_string(response)));
    }

    void run_program(int64_t index, const fuzz_case &program) {
        // every register starts from 0 but the inputs, as in the emulator
        stage("setup");
        for(uint32_t reg = 1; reg < registers; reg++){
            const auto input = program.inputs.find(reg);
            write_word(debug_base + reg, input == program.inputs.end() ? 0 : input->second, "a register");
        }

        stage("load");
        for(size_t i = 0; i < program.image.size(); i++) write_word(i, program.image[i], "the program");
        master.idle(10);

        stage("run");
        core_run.write(true);
        clk.wait_cycles(1);
        core_run.write(false);
        int64_t cycles = 0;
        bool faulted = false;
        while(!core_done.read() && cycles < max_run_cycles){
            if(core_fault.read()) {
                faulted = true;
                break;
            }
            clk.wait_cycles(1);
            cycles++;
        }
        const bool finished = !faulted && core_done.read();
        if(!finished) {
            // the core is still running, or stopped on a fault: the registers can only be read and the next program
            // loaded once it is idle, which a reset does. The registers keep their values through it
            stage("reset");
            reset_dut(4, 10);
        }
        master.idle(10);

        stage("read_back");
        std::vector<std::string> differences;
        if(faulted) differences.push_back(sctb::format("the core raised fault %lld cycles after run, it was reset", static_cast<long long>(cycles)));
        if(!faulted && !finished) {
            differences.push_back(sctb::format("done did not come within %lld cycles of run, the core was reset", static_cast<long long>(max_run_cycles)));
        }
        for(uint32_t reg = 0; reg < registers; reg++){
            uint64_t value = 0;
            const sctb::axi_response response = master.read(uint64_t(debug_base + reg) * 4, value);
            if(response != sctb::axi_response::okay) error(sctb::format("the read of r%u was answered %s", reg, sctb::to_string(response)));
            if(reg >= program.expected.size()) continue;
            const uint32_t expected = program.expected[reg];
            if(value != expected) {
                differences.push_back(sctb::format("r%u is %s (%g), the emulator has %s (%g)", reg, sctb::hex(value, 8).c_str(),
                                                   as_float(static_cast<uint32_t>(value)), sctb::hex(expected, 8).c_str(),
                                                   as_float(expected)));
            }
        }
        if(differences.empty()) return;

        failed_programs++;
        auto &report = sctb::reporter::instance();
        report.error(sctb::format("[program %lld] seed %u: %zu differences", static_cast<long long>(index), settings.seed, differences.size()));
        for(const std::string &difference : differences) report.info("    " + difference);
        report.info("    the program:\n" + without_empty_lines(program.reference));
        report.info("    the image:\n" + image_text(program.image));
    }

    // the reference has a line for each instruction, which is empty for the ones the toolchain can not write as C
    static std::string without_empty_lines(const std::string &text) {
        std::string result;
        size_t start = 0;
        while(start < text.size()){
            size_t end = text.find('\n', start);
            if(end == std::string::npos) end = text.size();
            if(end > start) result += (result.empty() ? "" : "\n") + text.substr(start, end - start);
            start = end + 1;
        }
        return result;
    }

    // the words of the image in hex, eight to a line, as they were written from address 0
    static std::string image_text(const std::vector<uint32_t> &image) {
        std::string text;
        for(size_t i = 0; i < image.size(); i++){
            if(i % 8 == 0) text += sctb::format("%s    %4zu:", i == 0 ? "" : "\n", i);
            text += " " + sctb::hex(image[i], 8);
        }
        return text;
    }

    fuzz_settings settings;
    std::unique_ptr<fuzz_source> source;
    const int64_t n_programs = vectors(100);
    int64_t failed_programs = 0;

    // the AXI port of the instruction store, which also reaches the registers through the debug interface
    sctb::axi_driver programmer{*this, "axi"};
    sctb::axi_master &master = programmer.get_master();
    sc_signal<bool> core_run{"core_run"};
    sc_signal<bool> core_done{"core_done"};
    sc_signal<bool> core_fault{"core_fault"};
};

SCTB_MAIN(fcore_fuzz_tb)
