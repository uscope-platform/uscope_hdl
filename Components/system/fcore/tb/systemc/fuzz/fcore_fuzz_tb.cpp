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
// For each program the core is told how many channels to run, the registers of each channel are cleared and given the
// inputs through the debug interface, the image is loaded through the AXI port of the instruction store, the common io
// is written through the DMA stream, the core is run, and the registers are read back. --no-common-io makes programs
// that only read registers. --registers=<n> is how many registers the programs use, 9 by default. --channels=<n> runs every program on n channels, 1 by default, each with its own
// inputs, and --channels=random picks the number for each program. A stored program is replayed with the channels it ran
// on.
//
// Every run is recorded in a SQLite database, --db=<file> (fuzz.sqlite by default), with the programs that did not pass,
// or all of them with --store-all: their outcome, image, inputs, expected registers and the registers that differ. A
// stored program is run again on its own with --replay=<program id>, and --save-fst writes its waveform to
// program_<id>.fst as well. --disassemble=<program id> prints a stored program as assembly, with its inputs, and runs
// nothing.
//
// --latencies measures the latency of each unit of the core: for each opcode, a program of that instruction alone and
// nops, and the cycles from the one the decoder hands it to the ALU to the one its result reaches the register or flag file,
// printed next to the latency the toolchain uses for it.
//
// A program that diverges is narrowed down to the first instruction, in program order, whose result differs. The core
// is followed through the results it writes to its register file, the emulator says which instruction each result it
// writes comes from, and the writes to each register are compared one by one, in order: the first that differs, or
// that one side makes and the other does not, is the one of the instruction of the emulator's write. A replay prints
// the writes of both, in order.
//
// Each divergence is given a cause: a write one side does not make, one of the known differences in how numbers are
// handled (NaNs, signed zeros, comparisons of negative numbers), or else a wrong value. A wrong value that is the result
// of another instruction of the program is traced back to it.
//
// --opcodes compares, for each opcode, how many of the programs of the last run that have it passed and how many did not,
// and marks the opcodes that are only in programs that did not pass. --clear deletes the database and runs nothing.
//
// --jobs=<n> splits a run over n processes, as a simulation only uses one core. Each runs its share of the programs with
// its own seed, the seed of the run plus the number of the job, and they all record into the same run of the database,
// which is reported once they are done. The output of a job goes to <database>.job<n>.log, kept only if the job breaks.
//
// The situations the programs put the pipeline in are counted, see fuzz_coverage.hpp, and the report ends with how many
// of them the run has been through, with a few of the ones it has not. All the bins are in the database.
//
// A run prints its progress and ends with a report: the programs that did not pass, by outcome, by the opcode of the
// first instruction that diverges, by cause, and by where the wrong values come from, each with the shortest program to
// replay. --verbose also prints each of those programs as it
// is found, with the log of the toolchain and the assertions of the RTL, which are off otherwise.

#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <exception>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <vector>

#include "Vfcore_fuzz_shim.h"
#include "fcore_fuzz_source.hpp"
#include "fcore_fuzz_version.hpp"
#include "fuzz_coverage.hpp"
#include "fuzz_store.hpp"
#include "sctb/axil.hpp"
#include "sctb/testbench.hpp"

extern char **environ;

class fcore_fuzz_tb : public sctb::testbench<Vfcore_fuzz_shim> {
public:
    fcore_fuzz_tb(int argc, char *argv[]) : fcore_fuzz_tb(arguments(argc, argv)) {executable = argv[0];}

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
        dut.flag_valid(flag_valid);
        dut.flag_dest(flag_dest);
        dut.flag_data(flag_data);
        dut.exec_opcode(exec_opcode);
        dut.common_valid(common_valid);
        dut.common_address(common_address);
        dut.common_data(common_data);
        sctb::spawn_every_cycle("writeback", clk, [this] {
            cycle++;
            if(!recording) return;
            if(writeback_valid.read()) core_writes.push_back({writeback_dest.read(), writeback_data.read(), cycle});
            if(flag_valid.read()) core_flag_writes.push_back({flag_dest.read(), flag_data.read(), cycle});
            if(exec_opcode.read() != 0) core_issues.push_back({exec_opcode.read(), cycle});
        });
        waveform.add("run", core_run);
        waveform.add("done", core_done);
        waveform.add("fault", core_fault);
        waveform.add("writeback_valid", writeback_valid);
        waveform.add("writeback_dest", writeback_dest);
        waveform.add("writeback_data", writeback_data);
        waveform.add("flag_valid", flag_valid);
        waveform.add("flag_dest", flag_dest);
        waveform.add("flag_data", flag_data);
        stages({"reset", "setup", "load", "run", "read_back"});
        settings.seed = static_cast<uint32_t>(opts.get_integer("seed", 1));
        settings.min_program_size = static_cast<uint32_t>(opts.get_integer("min-size", settings.min_program_size));
        settings.max_program_size = static_cast<uint32_t>(opts.get_integer("max-size", settings.max_program_size));
        settings.channels = opts.get("channels", "1") == "random" ? 0 : static_cast<uint32_t>(opts.get_integer("channels", 1));
        settings.active_registers = static_cast<uint32_t>(opts.get_integer("registers", settings.active_registers));
        settings.common_io = !opts.has("no-common-io");
        settings.quiet = !verbose;
        if(!verbose) {
            // the errors are counted but none is printed
            sctb::reporter::instance().set_max_printed_errors(-1);
            Verilated::assertOn(false);
        }
        // a program can not hang the test for more than its own limit
        timeout = sc_time(static_cast<double>(n_programs) * 500, SC_US);
    }

public:
    void run() override {
        stage("reset");
        reset_dut(4, 10);

        if(opts.has("clear")) {
            const std::string path = opts.get("db", "fuzz.sqlite");
            for(const char *suffix : {"", "-journal", "-wal", "-shm"}) std::remove((path + suffix).c_str());
            sctb::reporter::instance().info("deleted " + path);
            end_test();
            return;
        }

        try {
            store = std::make_unique<fuzz_store>(opts.get("db", "fuzz.sqlite"));
        } catch(const std::exception &failure) {
            error(failure.what());
            end_test();
            return;
        }

        // 0 is what random is turned into, it can not be asked for as a number
        const bool random = opts.get("channels", "1") == "random";
        if(!random && (settings.channels < 1 || settings.channels > settings.max_channels)) {
            error(sctb::format("--channels is random, or from 1 to %u", settings.max_channels));
            end_test();
            return;
        }

        // the inputs have to fit, and register 0 is not one of the registers of a program
        if(settings.active_registers < settings.max_inputs || settings.active_registers > registers - 1) {
            error(sctb::format("--registers is from %u to %u", settings.max_inputs, registers - 1));
            end_test();
            return;
        }

        const int64_t disassemble = opts.get_integer("disassemble", 0);
        const int64_t replay = opts.get_integer("replay", 0);
        if(opts.has("latencies")) {
            measure_latencies();
        } else if(opts.has("opcodes")) {
            print_opcodes();
        } else if(disassemble != 0) {
            print_program(disassemble);
        } else if(replay != 0) {
            replay_program(replay);
        } else if(jobs > 1 && !is_job) {
            fuzz_in_parallel();
        } else {
            fuzz();
        }
        end_test();
    }

private:
    // the registers of a channel, the ones of channel n starting at n times as many in the register file, and the word
    // address of the debug interface, the one after the instruction store
    static constexpr uint32_t registers = 64;
    // the flags of a channel, the core addresses the ones of channel n from n times as many
    static constexpr uint32_t flags = 16;
    static constexpr uint32_t debug_base = 4096;
    // what a run can take over a cycle for every word of the program on every channel, before the core is taken to hang
    static constexpr int64_t run_cycle_margin = 10000;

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
        // a job adds its programs to the run of the process that started it, numbered after the ones of the jobs before
        const int64_t run_id = is_job ? opts.get_integer("run", 0) : begin_run();
        const int64_t first = opts.get_integer("first", 0);
        const bool store_all = opts.has("store-all");

        std::vector<std::pair<std::string, int>> opcodes;
        for(const latency_probe &probe : fuzz_source::latency_probes()) opcodes.emplace_back(probe.opcode, probe.table_latency);
        // what a program can cover depends on its channels, so each number of them is counted on its own
        std::map<size_t, fuzz_coverage> coverage;
        for(uint32_t n = 1; n <= settings.max_channels; n++){
            if(settings.channels == 0 || settings.channels == n) coverage.emplace(n, fuzz_coverage(opcodes, static_cast<int>(n)));
        }

        // how many of the programs that have each opcode passed, and how many did not
        std::map<std::string, opcode_usage_line> usage;

        sctb::progress progress(n_programs, 10);
        int64_t failed = 0;
        for(int64_t index = 0; index < n_programs; index++){
            progress.update(index);
            const fuzz_case program = source->next();
            if(!program.error.empty()) {
                const int64_t id = store->store_program(run_id, first + index, "emulator_error", 0, program, {}, std::nullopt);
                // the programs that fail do not make a job fail, they are counted by the process that started it
                const std::string message = sctb::format("[program %lld] the emulator failed: %s, stored as program %lld",
                                                         static_cast<long long>(first + index), program.error.c_str(), static_cast<long long>(id));
                if(is_job) sctb::reporter::instance().info(message);
                else error(message);
                failed++;
                tell_parent(false);
                continue;
            }
            const program_result result = run_program(program);
            tell_parent(result.outcome == "passed");
            coverage.at(program.inputs.size()).add(program.instructions);
            std::set<std::string> used;
            for(const fuzz_instruction &instruction : program.instructions) used.insert(instruction.opcode);
            for(const std::string &opcode : used) {
                if(result.outcome == "passed") usage[opcode].passed++;
                else usage[opcode].failed++;
            }
            if(result.outcome != "passed") {
                failed++;
                // counted for the verdict, printed only when it is verbose
                if(!verbose && !is_job) error(result.outcome);
            }
            if(result.outcome == "passed" && !store_all) continue;
            const int64_t id = store->store_program(run_id, first + index, result.outcome, result.cycles, program, result.differences, result.divergence);
            if(result.outcome != "passed" && verbose) report(sctb::format("[program %lld] seed %u, stored as program %lld", static_cast<long long>(index),
                                                               settings.seed, static_cast<long long>(id)), program, result);
        }
        progress.finish();
        for(const auto &[channels, covered] : coverage){
            std::vector<coverage_bin> bins = covered.bins();
            if(settings.channels == 0) for(coverage_bin &bin : bins) bin.point += sctb::format(", %zu ch", channels);
            store->add_coverage(run_id, bins);
        }
        store->add_opcode_usage(run_id, usage);
        store->finish_run(run_id, failed);
        if(!is_job) print_summary(run_id, failed);
    }

    // a job sends a character for every program it is done with, which the process that started it counts
    void tell_parent(bool passed) {
        if(parent_pipe < 0) return;
        const char outcome = passed ? '.' : 'F';
        // only the progress is lost if it fails
        if(write(parent_pipe, &outcome, 1) != 1) return;
    }

    int64_t begin_run() {
        return store->begin_run({settings.seed, n_programs, settings.min_program_size, settings.max_program_size,
                                 FCORE_FUZZ_HDL_VERSION, FCORE_FUZZ_TOOLCHAIN_VERSION, settings.channels,
                                 FCORE_FUZZ_RTL_HASH, FCORE_FUZZ_FUZZER_HASH,
                                 settings.active_registers, static_cast<uint32_t>(jobs)});
    }

    // the run is split over copies of this program, which are waited for, and then reported as a whole
    void fuzz_in_parallel() {
        auto &reporter = sctb::reporter::instance();
        const int64_t run_id = begin_run();
        const std::string database = opts.get("db", "fuzz.sqlite");
        int outcomes[2];
        if(pipe(outcomes) != 0) {
            error(sctb::format("no pipe for the jobs: %s", std::strerror(errno)));
            return;
        }

        struct job {pid_t process; std::string log; int64_t programs;};
        std::vector<job> started;
        int64_t first = 0;
        for(int64_t i = 0; i < jobs; i++){
            const int64_t programs = n_programs / jobs + (i < n_programs % jobs ? 1 : 0);
            if(programs == 0) continue;
            std::vector<std::string> command = {
                executable, std::to_string(programs), "--db=" + database,
                "--run=" + std::to_string(run_id), "--first=" + std::to_string(first),
                "--progress-fd=" + std::to_string(outcomes[1]),
                "--seed=" + std::to_string(settings.seed + i),
                "--min-size=" + std::to_string(settings.min_program_size),
                "--max-size=" + std::to_string(settings.max_program_size),
                "--registers=" + std::to_string(settings.active_registers),
                "--channels=" + (settings.channels == 0 ? std::string("random") : std::to_string(settings.channels))
            };
            if(opts.has("store-all")) command.push_back("--store-all");
            if(!settings.common_io) command.push_back("--no-common-io");
            std::vector<char *> argv;
            for(std::string &argument : command) argv.push_back(argument.data());
            argv.push_back(nullptr);

            const std::string log = database + ".job" + std::to_string(i) + ".log";
            posix_spawn_file_actions_t output;
            posix_spawn_file_actions_init(&output);
            posix_spawn_file_actions_addclose(&output, outcomes[0]);
            posix_spawn_file_actions_addopen(&output, STDOUT_FILENO, log.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
            posix_spawn_file_actions_adddup2(&output, STDOUT_FILENO, STDERR_FILENO);
            pid_t process;
            const int status = posix_spawnp(&process, executable.c_str(), &output, nullptr, argv.data(), environ);
            posix_spawn_file_actions_destroy(&output);
            if(status != 0) error(sctb::format("job %lld could not be started: %s", static_cast<long long>(i), std::strerror(status)));
            else started.push_back({process, log, programs});
            first += programs;
        }

        reporter.info(sctb::format("running %lld programs in %zu jobs", static_cast<long long>(n_programs), started.size()));
        // the pipe ends when the last job closes it
        close(outcomes[1]);
        sctb::progress progress(n_programs, 10);
        int64_t received = 0;
        char buffer[256];
        for(ssize_t count; (count = read(outcomes[0], buffer, sizeof(buffer))) > 0;){
            for(ssize_t i = 0; i < count; i++){
                // counted for the verdict
                if(buffer[i] == 'F') error("diverged");
                progress.update(++received);
            }
        }
        close(outcomes[0]);

        int64_t done = 0;
        for(const job &running : started){
            int status = 0;
            if(waitpid(running.process, &status, 0) < 0 || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
                error("a job did not finish its programs, see " + running.log);
                continue;
            }
            std::remove(running.log.c_str());
            done += running.programs;
        }
        // the report would count the programs that never ran as passed
        if(done != n_programs) return;
        progress.finish();

        int64_t failed = 0;
        for(const report_line &outcome : store->summarise(run_id).outcomes) failed += outcome.programs;
        print_summary(run_id, failed);
    }

    // the report at the end of a run, from what is in the database
    void print_summary(int64_t run_id, int64_t failed) {
        auto &reporter = sctb::reporter::instance();
        const run_report summary = store->summarise(run_id);
        const auto line = [&](const std::string &name, int64_t programs, const std::string &example) {
            reporter.info(sctb::format("    %-20s %8lld  %5.1f%%  %s", name.c_str(), static_cast<long long>(programs),
                                       100.0 * static_cast<double>(programs) / static_cast<double>(n_programs), example.c_str()));
        };
        const auto example = [](int64_t id) {return sctb::format("e.g. program %lld", static_cast<long long>(id));};

        const std::string channels = settings.channels == 0 ? "random" : std::to_string(settings.channels);
        reporter.info(sctb::format("run %lld: %lld programs, seed %u, %s channels", static_cast<long long>(run_id), static_cast<long long>(n_programs),
                                   settings.seed, channels.c_str()));
        line("passed", n_programs - failed, "");
        for(const report_line &outcome : summary.outcomes) line(outcome.name, outcome.programs, example(outcome.example));
        const auto section = [&](const char *title, const std::vector<report_line> &lines) {
            if(lines.empty()) return;
            reporter.info(title);
            for(const report_line &entry : lines) line(entry.name, entry.programs, example(entry.example));
        };
        if(settings.channels == 0) section("channels of the programs that did not pass:", summary.channels);
        section("first diverging instruction:", summary.opcodes);
        section("cause:", summary.causes);
        section("the core wrote the result of another instruction:", summary.origins);
        section("how far that instruction is, in instructions:", summary.distances);
        if(!summary.coverage.empty()) reporter.info("pipeline coverage:");
        for(const coverage_line &point : summary.coverage){
            std::string missed;
            for(const std::string &bin : point.missed) missed += (missed.empty() ? "never: " : ", ") + bin;
            reporter.info(sctb::format("    %-20s %5lld of %-5lld %5.1f%%  %s", point.point.c_str(), static_cast<long long>(point.hit),
                                       static_cast<long long>(point.bins), 100.0 * static_cast<double>(point.hit) / static_cast<double>(point.bins),
                                       missed.c_str()));
        }
        reporter.info("database: " + opts.get("db", "fuzz.sqlite"));
    }

    // For each opcode, the cycles from the one the decoder hands it to the ALU to the one its result is written
    void measure_latencies() {
        auto &reporter = sctb::reporter::instance();
        reporter.info("opcode   core  toolchain  core - toolchain");
        for(const latency_probe &probe : fuzz_source::latency_probes()){
            fuzz_case program;
            program.image = probe.image;
            // operands that give every unit something to do: 2.0, 3.0 and 1.0
            program.inputs = {{{1, 0x40000000}, {2, 0x40400000}, {3, 0x3f800000}}};
            const program_result result = run_program(program);

            int64_t issued = -1;
            for(const core_issue &issue : core_issues){
                if(issue.opcode == probe.binary_opcode) {
                    issued = issue.cycle;
                    break;
                }
            }
            int64_t written = -1;
            // a comparison writes a flag, every other instruction a register
            for(const core_write &write : core_writes.empty() ? core_flag_writes : core_writes){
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

    // the opcodes of the programs of the last run, by how often the programs that have them did not pass
    void print_opcodes() {
        auto &reporter = sctb::reporter::instance();
        const std::vector<opcode_usage_line> lines = store->opcode_usage();
        if(lines.empty()) {
            reporter.info("the last run has no opcode counts");
            return;
        }
        reporter.info("opcode    passed    failed  failing");
        for(const opcode_usage_line &line : lines){
            const double share = 100.0 * static_cast<double>(line.failed) / static_cast<double>(line.passed + line.failed);
            reporter.info(sctb::format("%-7s %8lld  %8lld  %6.1f%%%s", line.opcode.c_str(), static_cast<long long>(line.passed),
                                       static_cast<long long>(line.failed), share, line.passed == 0 ? "  only in failing programs" : ""));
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
        const size_t channels = stored.program.inputs.size();
        for(size_t channel = 0; channel < channels; channel++){
            for(const auto &[reg, value] : stored.program.inputs[channel]){
                const std::string name = register_name(static_cast<uint32_t>(channel) * registers + reg, channels);
                reporter.info(sctb::format("    %s = %s (%g)", name.c_str(), sctb::hex(value, 8).c_str(), as_float(value)));
            }
        }
        if(!stored.program.common_io.empty()) {
            reporter.info("common io:");
            for(const auto &[cell, value] : stored.program.common_io){
                reporter.info(sctb::format("    r%uc = %s (%g)", cell, sctb::hex(value, 8).c_str(), as_float(value)));
            }
        }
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
        fuzz_case program = fuzz_source::analyse(stored.program.image, stored.program.inputs, stored.program.common_io);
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

        stage("setup");
        const uint32_t channels = static_cast<uint32_t>(program.inputs.size());
        const sctb::axi_response configured = control.get_master().write(0, channels);
        if(configured != sctb::axi_response::okay) error(sctb::format("the write of the channels was answered %s", sctb::to_string(configured)));
        // every register starts from 0 but the inputs, as in the emulator
        for(uint32_t channel = 0; channel < channels; channel++){
            const auto &inputs = program.inputs[channel];
            for(uint32_t reg = 1; reg < registers; reg++){
                const auto input = inputs.find(reg);
                write_word(debug_base + channel * registers + reg, input == inputs.end() ? 0 : input->second, "a register");
            }
        }

        stage("load");
        for(size_t i = 0; i < program.image.size(); i++) write_word(i, program.image[i], "the program");
        // after the program, whose header says which address of the DMA goes to which cell
        for(const auto &[cell, value] : program.common_io){
            common_address.write(cell);
            common_data.write(value);
            common_valid.write(true);
            clk.wait_cycles(1);
        }
        common_valid.write(false);
        master.idle(10);

        stage("run");
        core_writes.clear();
        core_flag_writes.clear();
        core_issues.clear();
        recording = true;
        core_run.write(true);
        clk.wait_cycles(1);
        core_run.write(false);
        bool faulted = false;
        const int64_t cycle_limit = static_cast<int64_t>(program.image.size()) * channels + run_cycle_margin;
        while(!core_done.read() && result.cycles < cycle_limit){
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
        for(uint32_t address = 0; address < channels * registers; address++){
            const uint32_t channel = address / registers;
            const uint32_t reg = address % registers;
            uint64_t value = 0;
            const sctb::axi_response response = master.read(uint64_t(debug_base + address) * 4, value);
            if(response != sctb::axi_response::okay) {
                error(sctb::format("the read of %s was answered %s", register_name(address, channels).c_str(), sctb::to_string(response)));
            }
            // a probe of the latencies has no expected registers
            if(channel >= program.expected.size() || reg >= program.expected[channel].size()) continue;
            const uint32_t expected = program.expected[channel][reg];
            if(value != expected) result.differences.push_back({address, static_cast<uint32_t>(value), expected});
        }
        // the flags are not read back, so the writes are compared even when the registers agree. A probe of the latencies
        // has nothing to compare with
        if(!program.expected.empty()) result.divergence = find_divergence(program);
        if(finished && (!result.differences.empty() || result.divergence.has_value())) result.outcome = "diverged";
        return result;
    }

    // the first instruction, in program order, whose result differs between the core and the emulator
    std::optional<program_divergence> find_divergence(const fuzz_case &program) const {
        // the writes to each register of each channel on both sides, in the order they were made, followed by the ones to
        // the flags, addressed in the same way. The ones to r0 are compared too, they have the value of the instruction
        // even if the register file stores 0
        const uint32_t size = static_cast<uint32_t>(program.inputs.size()) * registers;
        std::vector<std::vector<uint32_t>> core(2 * size);
        for(const core_write &write : core_writes) if(write.dest < size) core[write.dest].push_back(write.data);
        for(const core_write &write : core_flag_writes) {
            const uint32_t address = write.dest / flags * registers + write.dest % flags;
            if(address < size) core[size + address].push_back(write.data);
        }
        std::vector<std::vector<fuzz_writeback>> emulator(2 * size);
        for(const fuzz_writeback &write : program.emulator_writes) {
            const uint32_t address = write.channel * registers + write.reg;
            if(address < size && write.reg < registers) emulator[address].push_back(write);
        }
        for(const fuzz_writeback &write : program.emulator_flag_writes) {
            const uint32_t address = write.channel * registers + write.reg;
            if(address < size) emulator[size + address].push_back(write);
        }

        std::optional<program_divergence> first;
        for(uint32_t reg = 0; reg < 2 * size; reg++){
            size_t j = 0;
            while(j < core[reg].size() && j < emulator[reg].size() && core[reg][j] == emulator[reg][j].value) j++;
            if(j == core[reg].size() && j == emulator[reg].size()) continue;

            program_divergence divergence;
            divergence.reg = reg % size;
            divergence.flag = reg >= size;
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
            const std::vector<uint32_t> source_values = values_of(instruction, first->reg / registers);
            for(size_t i = 0; i < instruction.sources.size(); i++){
                const uint32_t source_value = i < source_values.size() ? source_values[i] : 0;
                first->operands += sctb::format("%sr%u%s = %s (%g)", i == 0 ? "" : ", ", instruction.sources[i], instruction.common[i] ? "c" : "",
                                                sctb::hex(source_value, 8).c_str(), as_float(source_value));
            }
        }
        if(first.has_value()) {
            first->cause = cause_of(*first, program);
            find_origin(*first, program);
        }
        return first;
    }

    // the values of the operands in a channel
    static std::vector<uint32_t> values_of(const fuzz_instruction &instruction, uint32_t channel) {
        return channel < instruction.source_values.size() ? instruction.source_values[channel] : std::vector<uint32_t>();
    }

    // a register from its address in the register file, with its channel when there is more than one
    static std::string register_name(uint32_t address, size_t channels, bool flag = false) {
        const char kind = flag ? 'f' : 'r';
        if(channels == 1) return sctb::format("%c%u", kind, address % registers);
        return sctb::format("%c%u of channel %u", kind, address % registers, address / registers);
    }

    static bool is_nan(uint32_t bits) {return (bits & 0x7fffffff) > 0x7f800000;}

    static std::string cause_of(const program_divergence &divergence, const fuzz_case &program) {
        if(!divergence.core.has_value()) return "dropped write";
        if(!divergence.emulator.has_value()) return "extra write";
        const std::string &opcode = divergence.opcode;
        std::vector<uint32_t> operands;
        if(divergence.instruction >= 0 && static_cast<size_t>(divergence.instruction) < program.instructions.size()) {
            operands = values_of(program.instructions[divergence.instruction], divergence.reg / registers);
        }

        const bool saturation = opcode == "satp" || opcode == "satn";
        const bool ordering = opcode == "bgt" || opcode == "ble";
        const bool arithmetic = opcode == "add" || opcode == "sub" || opcode == "mul" || opcode == "rec";
        // the other instructions work on bits, a NaN means nothing to them
        if(arithmetic || saturation || ordering || opcode == "fti") {
            if((arithmetic || saturation) && is_nan(*divergence.core) && is_nan(*divergence.emulator)) return "NaN bits";
            for(uint32_t operand : operands) if(is_nan(operand)) return "NaN operand";
        }
        if(operands.size() >= 2) {
            if(ordering && (operands[0] >> 31) && (operands[1] >> 31)) return "negative compare";
            if(saturation && (operands[0] & 0x7fffffff) == 0 && (operands[1] & 0x7fffffff) == 0) return "signed zero";
        }
        return "wrong value";
    }

    // the instruction closest to the diverging one whose result is the value the core wrote
    static void find_origin(program_divergence &divergence, const fuzz_case &program) {
        if(divergence.cause != "wrong value" && divergence.cause != "extra write") return;
        const uint32_t value = *divergence.core;
        // too many instructions give these for one of them to be the origin
        for(uint32_t common : {0x00000000u, 0x00000001u, 0x80000000u, 0xffffffffu, 0x7f800000u, 0xff800000u, 0x7fc00000u}){
            if(value == common) return;
        }
        int64_t closest = INT64_MAX;
        for(const fuzz_writeback &write : program.emulator_writes){
            if(write.channel != divergence.reg / registers || write.value != value || write.instruction >= program.instructions.size()) continue;
            if(static_cast<int64_t>(write.instruction) == divergence.instruction) continue;
            // an extra write has no instruction to measure from, the first match is taken
            const int64_t distance = divergence.instruction < 0 ? 0 : divergence.instruction - static_cast<int64_t>(write.instruction);
            const int64_t magnitude = distance < 0 ? -distance : distance;
            if(magnitude >= closest) continue;
            closest = magnitude;
            divergence.origin_opcode = program.instructions[write.instruction].opcode;
            if(divergence.instruction >= 0) divergence.origin_distance = distance;
        }
    }

    // the writes of the core and of the emulator, in order, for a replay
    void print_writes(const fuzz_case &program) const {
        auto &reporter = sctb::reporter::instance();
        reporter.info("    the writes of the core:");
        for(size_t i = 0; i < core_writes.size(); i++){
            reporter.info(sctb::format("        %4zu: %s = %s (%g)", i, register_name(core_writes[i].dest, program.inputs.size()).c_str(),
                                       sctb::hex(core_writes[i].data, 8).c_str(), as_float(core_writes[i].data)));
        }
        reporter.info("    the flag writes of the core:");
        for(size_t i = 0; i < core_flag_writes.size(); i++){
            reporter.info(sctb::format("        %4zu: f%u of channel %u = %u", i, core_flag_writes[i].dest % flags,
                                       core_flag_writes[i].dest / flags, core_flag_writes[i].data));
        }
        reporter.info("    the flag writes of the emulator:");
        for(size_t i = 0; i < program.emulator_flag_writes.size(); i++){
            const fuzz_writeback &write = program.emulator_flag_writes[i];
            const std::string text = write.instruction < program.instructions.size() ? program.instructions[write.instruction].text : "";
            reporter.info(sctb::format("        %4zu: f%u of channel %u = %u, instruction %u: %s", i, write.reg, write.channel,
                                       write.value, write.instruction, text.c_str()));
        }
        reporter.info("    the writes of the emulator:");
        for(size_t i = 0; i < program.emulator_writes.size(); i++){
            const fuzz_writeback &write = program.emulator_writes[i];
            const std::string text = write.instruction < program.instructions.size() ? program.instructions[write.instruction].text : "";
            const std::string name = register_name(write.channel * registers + write.reg, program.inputs.size());
            reporter.info(sctb::format("        %4zu: %s = %s (%g), instruction %u: %s", i, name.c_str(), sctb::hex(write.value, 8).c_str(),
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
            reporter.info(sctb::format("    %s is %s (%g), the emulator has %s (%g)", register_name(difference.reg, program.inputs.size()).c_str(),
                                       sctb::hex(difference.core, 8).c_str(), as_float(difference.core), sctb::hex(difference.emulator, 8).c_str(),
                                       as_float(difference.emulator)));
        }
        if(result.divergence.has_value()) {
            const program_divergence &divergence = *result.divergence;
            const std::string name = register_name(divergence.reg, program.inputs.size(), divergence.flag);
            if(divergence.instruction >= 0) {
                reporter.info(sctb::format("    first divergence: instruction %lld, %s", static_cast<long long>(divergence.instruction), divergence.text.c_str()));
                if(!divergence.operands.empty()) reporter.info("        operands in the emulator: " + divergence.operands);
            } else {
                reporter.info(sctb::format("    first divergence: %s, which the core writes more times than the emulator", name.c_str()));
            }
            reporter.info(sctb::format("        %s: the core wrote %s, the emulator %s", name.c_str(), value_text(divergence.core).c_str(),
                                       value_text(divergence.emulator).c_str()));
            reporter.info("        cause: " + divergence.cause);
            if(!divergence.origin_opcode.empty()) {
                std::string origin = "        the value of the core is the result of a " + divergence.origin_opcode;
                if(divergence.origin_distance.has_value()) {
                    const long long distance = *divergence.origin_distance;
                    origin += sctb::format(" %lld instructions %s", distance < 0 ? -distance : distance, distance < 0 ? "later" : "earlier");
                }
                reporter.info(origin);
            }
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
    const bool verbose = opts.has("verbose");
    const int64_t jobs = opts.get_integer("jobs", 1);
    // started by a run with --jobs to do a share of it
    const bool is_job = opts.has("run");
    const int parent_pipe = static_cast<int>(opts.get_integer("progress-fd", -1));
    std::string executable;

    // the AXI port of the instruction store, which also reaches the registers through the debug interface
    sctb::axi_driver programmer{*this, "axi"};
    sctb::axi_master &master = programmer.get_master();
    // the control registers of the core
    sctb::axil_driver control{*this, "control"};
    sc_signal<bool> core_run{"core_run"};
    sc_signal<bool> core_done{"core_done"};
    sc_signal<bool> core_fault{"core_fault"};
    // the results the core writes to its register file while a program runs
    sc_signal<bool> writeback_valid{"writeback_valid"};
    sc_signal<uint32_t> writeback_dest{"writeback_dest"};
    sc_signal<uint32_t> writeback_data{"writeback_data"};
    sc_signal<bool> flag_valid{"flag_valid"};
    sc_signal<uint32_t> flag_dest{"flag_dest"};
    sc_signal<uint32_t> flag_data{"flag_data"};
    sc_signal<uint32_t> exec_opcode{"exec_opcode"};
    // the DMA write stream, for the common io
    sc_signal<bool> common_valid{"common_valid"};
    sc_signal<uint32_t> common_address{"common_address"};
    sc_signal<uint32_t> common_data{"common_data"};
    bool recording = false;
    int64_t cycle = 0;
    std::vector<core_write> core_writes;
    std::vector<core_write> core_flag_writes;
    std::vector<core_issue> core_issues;
};

SCTB_MAIN(fcore_fuzz_tb)
