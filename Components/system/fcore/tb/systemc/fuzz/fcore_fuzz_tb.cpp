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
// is loaded through the AXI port of the instruction store, the core is run, and the registers are read back.
//
// Every run is recorded in a SQLite database, --db=<file> (fuzz.sqlite by default), with the programs that did not pass,
// or all of them with --store-all: their outcome, image, inputs, expected registers and the registers that differ. A
// stored program is run again on its own with --replay=<program id>, and --save-fst writes its waveform to
// program_<id>.fst as well. --disassemble=<program id> prints a stored program as assembly, with its inputs, and runs
// nothing.
//
// --latencies measures the latency of each unit of the core: for each opcode, a program of that instruction alone and
// nops, and the cycles from the one the decoder hands it to the ALU to the one its result reaches the register file,
// printed next to the latency the toolchain uses for it.
//
// A program that diverges is narrowed down to the first instruction, in program order, whose result differs. The core
// is followed through the results it writes to its register file, the emulator says which instruction each result it
// writes comes from, and the writes to each register are compared one by one, in order: the first that differs, or
// that one side makes and the other does not, is the one of the instruction of the emulator's write. A replay prints
// the writes of both, in order.
//
// --silent prints only a line every 50 programs and the summary: the programs that do not pass are still counted, which
// fails the test, and stored, but not printed, and the log of the toolchain and the assertions of the RTL are off.

#include <cstdint>
#include <cstring>
#include <exception>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "Vfcore_fuzz_shim.h"
#include "fcore_fuzz_source.hpp"
#include "fuzz_store.hpp"
#include "sctb/testbench.hpp"

class fcore_fuzz_tb : public sctb::testbench<Vfcore_fuzz_shim> {
public:
    fcore_fuzz_tb(int argc, char *argv[]) : fcore_fuzz_tb(arguments(argc, argv)) {}

private:
    // --save-fst with --replay=<id> is --trace=program_<id>.fst for the bench, which sets the waveform up from it
    static std::vector<char *> &arguments(int argc, char *argv[]) {
        static std::string trace;
        static std::vector<char *> result;
        result.assign(argv, argv + argc);
        bool save = false;
        std::string replay;
        for(int i = 1; i < argc; i++){
            const std::string argument = argv[i];
            if(argument == "--save-fst") save = true;
            if(argument.rfind("--replay=", 0) == 0) replay = argument.substr(std::string("--replay=").size());
        }
        if(save && !replay.empty()) {
            trace = "--trace=program_" + replay + ".fst";
            result.push_back(trace.data());
        }
        return result;
    }

    explicit fcore_fuzz_tb(std::vector<char *> &args) :
        testbench(static_cast<int>(args.size()), args.data(), {{"programs", "how many random programs to run, 100 by default"}}) {
        dut.run(core_run);
        dut.done(core_done);
        dut.fault(core_fault);
        dut.writeback_valid(writeback_valid);
        dut.writeback_dest(writeback_dest);
        dut.writeback_data(writeback_data);
        dut.exec_opcode(exec_opcode);
        sctb::spawn_every_cycle("writeback", clk, [this] {
            cycle++;
            if(!recording) return;
            if(writeback_valid.read()) core_writes.push_back({writeback_dest.read(), writeback_data.read(), cycle});
            if(exec_opcode.read() != 0) core_issues.push_back({exec_opcode.read(), cycle});
        });
        waveform.add("run", core_run);
        waveform.add("done", core_done);
        waveform.add("fault", core_fault);
        waveform.add("writeback_valid", writeback_valid);
        waveform.add("writeback_dest", writeback_dest);
        waveform.add("writeback_data", writeback_data);
        stages({"reset", "setup", "load", "run", "read_back"});
        settings.seed = static_cast<uint32_t>(opts.get_integer("seed", 1));
        settings.min_program_size = static_cast<uint32_t>(opts.get_integer("min-size", settings.min_program_size));
        settings.max_program_size = static_cast<uint32_t>(opts.get_integer("max-size", settings.max_program_size));
        settings.quiet = silent;
        if(silent) {
            // the errors are counted but none is printed
            sctb::reporter::instance().set_max_printed_errors(-1);
            Verilated::assertOn(false);
        }
        // a program can not hang the test for more than its own limit
        timeout = sc_time(static_cast<double>(n_programs) * 200, SC_US);
    }

public:
    void run() override {
        stage("reset");
        reset_dut(4, 10);

        try {
            store = std::make_unique<fuzz_store>(opts.get("db", "fuzz.sqlite"));
        } catch(const std::exception &failure) {
            error(failure.what());
            end_test();
            return;
        }

        const int64_t disassemble = opts.get_integer("disassemble", 0);
        const int64_t replay = opts.get_integer("replay", 0);
        if(opts.has("latencies")) {
            measure_latencies();
        } else if(disassemble != 0) {
            print_program(disassemble);
        } else if(replay != 0) {
            replay_program(replay);
        } else {
            fuzz();
        }
        end_test();
    }

private:
    // the registers of channel 0, and the word address of the debug interface, the one after the instruction store
    static constexpr uint32_t registers = 64;
    static constexpr uint32_t debug_base = 4096;
    static constexpr int64_t max_run_cycles = 10000;
    // the programs between two lines of --silent
    static constexpr int64_t silent_step = 50;

    /// What happened to a program on the core
    struct program_result {
        std::string outcome = "passed";
        int64_t cycles = 0;
        std::vector<register_difference> differences;
        std::optional<program_divergence> divergence;
    };

    /// A result the core wrote to its register file, and the cycle it did
    struct core_write {
        uint32_t dest;
        uint32_t data;
        int64_t cycle;
    };

    /// An opcode the decoder handed the ALU, and the cycle it did
    struct core_issue {
        uint32_t opcode;
        int64_t cycle;
    };

    void error(const std::string &message) {sctb::reporter::instance().error(message);}

    static float as_float(uint32_t bits) {
        float value;
        std::memcpy(&value, &bits, sizeof(value));
        return value;
    }

    void fuzz() {
        try {
            source = std::make_unique<fuzz_source>(settings);
        } catch(const std::exception &failure) {
            error(sctb::format("the fuzzer refused the settings: %s", failure.what()));
            return;
        }
        const int64_t run_id = store->begin_run({settings.seed, n_programs, settings.min_program_size, settings.max_program_size,
                                                 FCORE_FUZZ_HDL_VERSION, FCORE_FUZZ_TOOLCHAIN_VERSION});
        const bool store_all = opts.has("store-all");

        sctb::progress progress(n_programs);
        int64_t failed = 0;
        for(int64_t index = 0; index < n_programs; index++){
            if(silent) {
                if(index > 0 && index % silent_step == 0) {
                    sctb::reporter::instance().info(sctb::format("%lld of %lld programs, %lld did not pass", static_cast<long long>(index),
                                                                 static_cast<long long>(n_programs), static_cast<long long>(failed)));
                }
            } else {
                progress.update(index);
            }
            const fuzz_case program = source->next();
            if(!program.error.empty()) {
                const int64_t id = store->store_program(run_id, index, "emulator_error", 0, program, {}, std::nullopt);
                error(sctb::format("[program %lld] the emulator failed: %s, stored as program %lld", static_cast<long long>(index),
                                   program.error.c_str(), static_cast<long long>(id)));
                failed++;
                continue;
            }
            const program_result result = run_program(program);
            if(result.outcome != "passed") {
                failed++;
                // counted for the verdict, printed only when it is not silent
                if(silent) error(result.outcome);
            }
            if(result.outcome == "passed" && !store_all) continue;
            const int64_t id = store->store_program(run_id, index, result.outcome, result.cycles, program, result.differences, result.divergence);
            if(result.outcome != "passed" && !silent) report(sctb::format("[program %lld] seed %u, stored as program %lld", static_cast<long long>(index),
                                                               settings.seed, static_cast<long long>(id)), program, result);
        }
        if(!silent) progress.finish();
        store->finish_run(run_id, failed);
        sctb::reporter::instance().info(sctb::format("run %lld: %lld programs, seed %u, %lld did not pass", static_cast<long long>(run_id),
                                                     static_cast<long long>(n_programs), settings.seed, static_cast<long long>(failed)));
    }

    // For each opcode, the cycles from the one the decoder hands it to the ALU to the one its result is written
    void measure_latencies() {
        auto &reporter = sctb::reporter::instance();
        reporter.info("opcode   core  toolchain  core - toolchain");
        for(const latency_probe &probe : fuzz_source::latency_probes()){
            fuzz_case program;
            program.image = probe.image;
            // operands that give every unit something to do: 2.0, 3.0 and 1.0
            program.inputs = {{1, 0x40000000}, {2, 0x40400000}, {3, 0x3f800000}};
            const program_result result = run_program(program);

            int64_t issued = -1;
            for(const core_issue &issue : core_issues){
                if(issue.opcode == probe.binary_opcode) {
                    issued = issue.cycle;
                    break;
                }
            }
            int64_t written = -1;
            for(const core_write &write : core_writes){
                if(issued >= 0 && write.cycle >= issued) {
                    written = write.cycle;
                    break;
                }
            }
            if(result.outcome != "passed" && result.outcome != "diverged") {
                error(sctb::format("%-7s the probe ended with %s", probe.opcode.c_str(), result.outcome.c_str()));
            } else if(issued < 0) {
                error(sctb::format("%-7s the decoder never handed it to the ALU", probe.opcode.c_str()));
            } else if(written < 0) {
                error(sctb::format("%-7s no result was written", probe.opcode.c_str()));
            } else {
                const int64_t latency = written - issued;
                reporter.info(sctb::format("%-7s %5lld  %9d  %16lld", probe.opcode.c_str(), static_cast<long long>(latency), probe.table_latency,
                                           static_cast<long long>(latency - probe.table_latency)));
            }
        }
    }

    // a stored program as assembly, with its inputs
    void print_program(int64_t id) {
        stored_program stored;
        try {
            stored = store->load_program(id);
        } catch(const std::exception &failure) {
            error(failure.what());
            return;
        }
        auto &reporter = sctb::reporter::instance();
        reporter.info(sctb::format("program %lld: number %lld of run %lld, seed %u, stored as %s", static_cast<long long>(id),
                                   static_cast<long long>(stored.number), static_cast<long long>(stored.run), stored.seed, stored.outcome.c_str()));
        reporter.info("inputs:");
        for(const auto &[reg, value] : stored.program.inputs) reporter.info(sctb::format("    r%u = %s (%g)", reg, sctb::hex(value, 8).c_str(), as_float(value)));
        reporter.info("program:\n" + fuzz_source::disassemble(stored.program.image));
    }

    void replay_program(int64_t id) {
        stored_program stored;
        try {
            stored = store->load_program(id);
        } catch(const std::exception &failure) {
            error(failure.what());
            return;
        }
        sctb::reporter::instance().info(sctb::format("replaying program %lld: number %lld of run %lld, seed %u, stored as %s",
                                                     static_cast<long long>(id), static_cast<long long>(stored.number),
                                                     static_cast<long long>(stored.run), stored.seed, stored.outcome.c_str()));
        // the instructions and what the emulator does with them are made again, with the toolchain as it is now
        fuzz_case program = fuzz_source::analyse(stored.program.image, stored.program.inputs);
        program.reference = stored.program.reference;
        if(!program.error.empty()) {
            error(sctb::format("program %lld can not be analysed: %s", static_cast<long long>(id), program.error.c_str()));
            return;
        }
        if(program.expected != stored.program.expected) {
            sctb::reporter::instance().info("the emulator does not give the registers it gave when the program was stored, the ones it gives now are used");
        }
        const program_result result = run_program(program);
        if(result.outcome == "passed") {
            sctb::reporter::instance().info(sctb::format("program %lld passed", static_cast<long long>(id)));
        } else {
            report(sctb::format("[program %lld] replayed", static_cast<long long>(id)), program, result);
            print_writes(program);
        }
    }

    void write_word(uint64_t word_address, uint32_t value, const char *what) {
        const sctb::axi_response response = master.write(word_address * 4, value);
        if(response != sctb::axi_response::okay) error(sctb::format("the write of %s was answered %s", what, sctb::to_string(response)));
    }

    program_result run_program(const fuzz_case &program) {
        program_result result;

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
        core_writes.clear();
        core_issues.clear();
        recording = true;
        core_run.write(true);
        clk.wait_cycles(1);
        core_run.write(false);
        bool faulted = false;
        while(!core_done.read() && result.cycles < max_run_cycles){
            if(core_fault.read()) {
                faulted = true;
                break;
            }
            clk.wait_cycles(1);
            result.cycles++;
        }
        const bool finished = !faulted && core_done.read();
        // the register file takes no result once the core is done
        recording = false;
        if(!finished) {
            // the core is still running, or stopped on a fault: the registers can only be read and the next program
            // loaded once it is idle, which a reset does. The registers keep their values through it
            result.outcome = faulted ? "fault" : "hang";
            stage("reset");
            reset_dut(4, 10);
        }
        master.idle(10);

        stage("read_back");
        for(uint32_t reg = 0; reg < registers; reg++){
            uint64_t value = 0;
            const sctb::axi_response response = master.read(uint64_t(debug_base + reg) * 4, value);
            if(response != sctb::axi_response::okay) error(sctb::format("the read of r%u was answered %s", reg, sctb::to_string(response)));
            if(reg >= program.expected.size()) continue;
            if(value != program.expected[reg]) result.differences.push_back({reg, static_cast<uint32_t>(value), program.expected[reg]});
        }
        if(finished && !result.differences.empty()) result.outcome = "diverged";
        if(!result.differences.empty()) result.divergence = find_divergence(program);
        return result;
    }

    // the first instruction, in program order, whose result differs between the core and the emulator
    std::optional<program_divergence> find_divergence(const fuzz_case &program) const {
        // the writes to each register on both sides, in the order they were made. r0 is always 0
        std::vector<std::vector<uint32_t>> core(registers);
        for(const core_write &write : core_writes) if(write.dest > 0 && write.dest < registers) core[write.dest].push_back(write.data);
        std::vector<std::vector<fuzz_writeback>> emulator(registers);
        for(const fuzz_writeback &write : program.emulator_writes) if(write.reg > 0 && write.reg < registers) emulator[write.reg].push_back(write);

        std::optional<program_divergence> first;
        for(uint32_t reg = 1; reg < registers; reg++){
            size_t j = 0;
            while(j < core[reg].size() && j < emulator[reg].size() && core[reg][j] == emulator[reg][j].value) j++;
            if(j == core[reg].size() && j == emulator[reg].size()) continue;

            program_divergence divergence;
            divergence.reg = reg;
            if(j < core[reg].size()) divergence.core = core[reg][j];
            if(j < emulator[reg].size()) {
                divergence.emulator = emulator[reg][j].value;
                divergence.instruction = emulator[reg][j].instruction;
            }
            // a write the core makes and the emulator does not has no instruction, it goes after the ones that have one
            const auto order = [](int64_t instruction) {return instruction < 0 ? INT64_MAX : instruction;};
            if(!first.has_value() || order(divergence.instruction) < order(first->instruction)) first = divergence;
        }

        if(first.has_value() && first->instruction >= 0 && static_cast<size_t>(first->instruction) < program.instructions.size()) {
            const fuzz_instruction &instruction = program.instructions[first->instruction];
            first->opcode = instruction.opcode;
            first->text = instruction.text;
            for(size_t i = 0; i < instruction.sources.size(); i++){
                const uint32_t source_value = i < instruction.source_values.size() ? instruction.source_values[i] : 0;
                first->operands += sctb::format("%sr%u = %s (%g)", i == 0 ? "" : ", ", instruction.sources[i], sctb::hex(source_value, 8).c_str(),
                                                as_float(source_value));
            }
        }
        return first;
    }

    // the writes of the core and of the emulator, in order, for a replay
    void print_writes(const fuzz_case &program) const {
        auto &reporter = sctb::reporter::instance();
        reporter.info("    the writes of the core:");
        for(size_t i = 0; i < core_writes.size(); i++){
            reporter.info(sctb::format("        %4zu: r%u = %s (%g)", i, core_writes[i].dest, sctb::hex(core_writes[i].data, 8).c_str(),
                                       as_float(core_writes[i].data)));
        }
        reporter.info("    the writes of the emulator:");
        for(size_t i = 0; i < program.emulator_writes.size(); i++){
            const fuzz_writeback &write = program.emulator_writes[i];
            const std::string text = write.instruction < program.instructions.size() ? program.instructions[write.instruction].text : "";
            reporter.info(sctb::format("        %4zu: r%u = %s (%g), instruction %u: %s", i, write.reg, sctb::hex(write.value, 8).c_str(),
                                       as_float(write.value), write.instruction, text.c_str()));
        }
    }

    static std::string value_text(const std::optional<uint32_t> &value) {
        if(!value.has_value()) return "nothing";
        return sctb::format("%s (%g)", sctb::hex(*value, 8).c_str(), as_float(*value));
    }

    void report(const std::string &title, const fuzz_case &program, const program_result &result) {
        auto &reporter = sctb::reporter::instance();
        reporter.error(sctb::format("%s: %s after %lld cycles, %zu registers differ", title.c_str(), result.outcome.c_str(),
                                    static_cast<long long>(result.cycles), result.differences.size()));
        for(const register_difference &difference : result.differences){
            reporter.info(sctb::format("    r%u is %s (%g), the emulator has %s (%g)", difference.reg, sctb::hex(difference.core, 8).c_str(),
                                       as_float(difference.core), sctb::hex(difference.emulator, 8).c_str(), as_float(difference.emulator)));
        }
        if(result.divergence.has_value()) {
            const program_divergence &divergence = *result.divergence;
            if(divergence.instruction >= 0) {
                reporter.info(sctb::format("    first divergence: instruction %lld, %s", static_cast<long long>(divergence.instruction), divergence.text.c_str()));
                if(!divergence.operands.empty()) reporter.info("        operands in the emulator: " + divergence.operands);
            } else {
                reporter.info(sctb::format("    first divergence: r%u, which the core writes more times than the emulator", divergence.reg));
            }
            reporter.info(sctb::format("        r%u: the core wrote %s, the emulator %s", divergence.reg, value_text(divergence.core).c_str(),
                                       value_text(divergence.emulator).c_str()));
        }
        reporter.info("    the program:\n" + without_empty_lines(program.reference));
        reporter.info("    the image:\n" + image_text(program.image));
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
    std::unique_ptr<fuzz_store> store;
    const int64_t n_programs = vectors(100);
    const bool silent = opts.has("silent");

    // the AXI port of the instruction store, which also reaches the registers through the debug interface
    sctb::axi_driver programmer{*this, "axi"};
    sctb::axi_master &master = programmer.get_master();
    sc_signal<bool> core_run{"core_run"};
    sc_signal<bool> core_done{"core_done"};
    sc_signal<bool> core_fault{"core_fault"};
    // the results the core writes to its register file while a program runs
    sc_signal<bool> writeback_valid{"writeback_valid"};
    sc_signal<uint32_t> writeback_dest{"writeback_dest"};
    sc_signal<uint32_t> writeback_data{"writeback_data"};
    sc_signal<uint32_t> exec_opcode{"exec_opcode"};
    bool recording = false;
    int64_t cycle = 0;
    std::vector<core_write> core_writes;
    std::vector<core_issue> core_issues;
};

SCTB_MAIN(fcore_fuzz_tb)
