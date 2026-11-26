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

// Self checking testbench for axil_crossbar_simplified with one master and 8 slaves, played by sctb::axil_master and
// sctb::axil_slave. The slave n is at the address n << 28, an address from 0x80000000 up is not a slave. The odd
// slaves only take the write address once the write data is there, which the shim does in front of them.
//
// What the crossbar has to do is written down in the model, as the RTL does not say it:
//   * a write or a read goes to the slave the address says, with the address, the data and the strobe unchanged, and
//     only to that one. A monitor on every slave hands what the slave saw to a scoreboard
//   * what the slave answers goes back to the master, an error included. A monitor on the master hands what it got
//     to a scoreboard
//   * an address that is not a slave is answered by the crossbar with DECERR, and no slave sees it
//   * a write and a read can be in flight at the same time
//
// The test runs in three parts:
//   1. one transaction at a time, writes and reads mixed, with a random slave latency and now and then an error
//   2. a thread that writes and one that reads at the same time, the reads on words the writes never touch
//   3. addresses that are not a slave
//
// A signal of SystemC can only be driven by one thread, so every read is done by a thread of its own, which the
// sequence hands the reads to, and every write by the sequence

#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <random>
#include <string>
#include <vector>

#include "Vaxil_crossbar_simplified_shim.h"
#include "sctb/axil.hpp"
#include "sctb/checks.hpp"
#include "sctb/clocking.hpp"
#include "sctb/coverage.hpp"
#include "sctb/options.hpp"
#include "sctb/progress.hpp"
#include "sctb/report.hpp"
#include "sctb/run.hpp"
#include "sctb/scoreboard.hpp"
#include "sctb/trace.hpp"
#include "sctb/verilator.hpp"

constexpr int slaves = 8;
// the words of a slave that are written, and the ones that are only read while the writes run alongside
constexpr int written_words = 16;
constexpr int read_only_words = 16;

/// What the crossbar has to do to a transaction: it goes to the slave of its address, whose answer is the answer of
/// the master, and an address without a slave is answered with DECERR. The model also holds what the slaves have
/// in their memories
class axil_crossbar_model {
public:
    /// The slave an address is in, or -1 when there is none
    int decode(uint64_t address) const {return address < (uint64_t(slaves) << 28) ? static_cast<int>(address >> 28) : -1;}

    /// slave_response is what the slave answers, which the master gets when the address is a slave
    sctb::axil_write write(uint64_t address, uint32_t data, uint32_t strobe, sctb::axi_response slave_response) {
        sctb::axil_write result;
        result.address = address;
        result.data = data;
        result.strobe = strobe;
        result.response = decode(address) >= 0 ? slave_response : sctb::axi_response::decerr;
        if(result.response == sctb::axi_response::okay) {
            uint32_t mask = 0;
            for(int byte = 0; byte < 4; byte++) if(strobe & (1u << byte)) mask |= 0xffu << (8 * byte);
            memory[address] = (memory[address] & ~mask) | (data & mask);
        }
        return result;
    }

    sctb::axil_read read(uint64_t address, sctb::axi_response slave_response) {
        sctb::axil_read result;
        result.address = address;
        result.response = decode(address) >= 0 ? slave_response : sctb::axi_response::decerr;
        result.data = result.response == sctb::axi_response::okay ? memory[address] : 0;
        return result;
    }

    /// For the words that are put in the memory of a slave before the test
    void poke(uint64_t address, uint32_t data) {memory[address] = data;}

    /// Empty when the transaction is the expected one, otherwise what is wrong with it. An answer that is an error has
    /// no data to look at
    std::string compare(const sctb::axil_write &expected, const sctb::axil_write &actual) const {return sctb::compare(expected, actual);}
    std::string compare_read(const sctb::axil_read &expected, const sctb::axil_read &actual) const {
        sctb::axil_read wanted = expected;
        if(expected.response != sctb::axi_response::okay) wanted.data = actual.data;
        return sctb::compare(wanted, actual);
    }

    static std::vector<std::string> target_names() {
        std::vector<std::string> names;
        for(int slave = 0; slave < slaves; slave++) names.push_back("slave" + std::to_string(slave));
        names.push_back("unmapped");
        return names;
    }

private:
    std::map<uint64_t, uint32_t> memory;
};

class axil_crossbar_sequence {
public:
    using write_board = sctb::scoreboard<sctb::axil_write>;
    using read_board = sctb::scoreboard<sctb::axil_read>;

    axil_crossbar_sequence(
        axil_crossbar_model &model,
        sctb::axil_master &master,
        std::vector<std::unique_ptr<sctb::axil_responder>> &responders,
        const sctb::clock &clk,
        sc_signal<bool> &reset,
        write_board &master_writes,
        read_board &master_reads,
        std::vector<std::unique_ptr<write_board>> &slave_writes,
        std::vector<std::unique_ptr<read_board>> &slave_reads,
        sctb::coverpoint &targets,
        sctb::coverpoint &responses,
        sctb::covergroup &coverage,
        int64_t n_vectors
    ) :
        model(model), master(master), responders(responders), clk(clk), reset(reset), master_writes(master_writes),
        master_reads(master_reads), slave_writes(slave_writes), slave_reads(slave_reads), targets(targets),
        responses(responses), coverage(coverage), n_vectors(n_vectors), rng(1) {}

    void run() {
        sctb::reset_sequence(reset, clk, 4);
        clk.wait_cycles(10);
        sctb::spawn("reads", [this] {read_thread();});

        // the words that are only read, so that the reads that run alongside the writes have something to check
        for(int slave = 0; slave < slaves; slave++){
            for(int word = 0; word < read_only_words; word++){
                const uint64_t address = read_only_address(slave, word);
                const auto data = static_cast<uint32_t>(rng());
                responders[slave]->get_slave().poke(address, data);
                model.poke(address, data);
            }
        }

        // 1. one at a time
        sctb::progress progress(n_vectors);
        for(int64_t i = 0; i < n_vectors; i++){
            progress.update(i);
            one_at_a_time(written_address(rng() % slaves, rng() % written_words));
        }
        progress.finish();

        // 2. writes and reads at the same time, every slave with its own latency, no errors
        for(auto &responder : responders){
            responder->get_slave().set_latency(static_cast<uint32_t>(rng() % 4));
            responder->get_slave().set_response(sctb::axi_response::okay);
        }
        read_jobs.push_back([this] {concurrent_reads();});
        concurrent_writes();
        wait_for_reads();

        // 3. an address that is not a slave
        for(int i = 0; i < 20; i++) one_at_a_time(uint64_t(slaves + rng() % 8) << 28 | uint64_t(rng() % written_words) << 2);

        // everything that was sent has to have come out
        const int64_t drain_cycles = 200;
        sctb::drain(master_writes, clk, drain_cycles);
        sctb::drain(master_reads, clk, drain_cycles);
        for(auto &board : slave_writes) sctb::drain(*board, clk, drain_cycles);
        for(auto &board : slave_reads) sctb::drain(*board, clk, drain_cycles);
        master_writes.finish();
        master_reads.finish();
        for(auto &board : slave_writes) board->finish();
        for(auto &board : slave_reads) board->finish();
        coverage.report();
        sctb::finish();
    }

private:
    static uint64_t written_address(uint64_t slave, uint64_t word) {return slave << 28 | word << 2;}
    static uint64_t read_only_address(uint64_t slave, uint64_t word) {return slave << 28 | (written_words + word) << 2;}

    static size_t response_bin(sctb::axi_response response) {
        return response == sctb::axi_response::okay ? 0 : response == sctb::axi_response::slverr ? 1 : 2;
    }

    // a write or a read on its own, the slave it goes to gets a random latency and one time in eight answers SLVERR
    void one_at_a_time(uint64_t address) {
        const int slave = model.decode(address);
        targets.hit(slave >= 0 ? slave : slaves);
        sctb::axi_response slave_response = sctb::axi_response::okay;
        if(slave >= 0) {
            if(rng() % 8 == 0) slave_response = sctb::axi_response::slverr;
            responders[slave]->get_slave().set_latency(static_cast<uint32_t>(rng() % 4));
            responders[slave]->get_slave().set_response(slave_response);
        }
        if(rng() % 3 != 0) {
            write(address, slave_response);
        } else {
            read_jobs.push_back([this, address, slave_response] {read(address, slave_response);});
            wait_for_reads();
        }
        if(slave >= 0) responders[slave]->get_slave().set_response(sctb::axi_response::okay);
    }

    // the scoreboards are told what the master has to get and the slave has to see before it is sent
    void write(uint64_t address, sctb::axi_response slave_response) {
        const int slave = model.decode(address);
        const auto expected = model.write(address, static_cast<uint32_t>(rng()), rng() % 16, slave_response);
        responses.hit(response_bin(expected.response));
        master_writes.expect(expected);
        if(slave >= 0) slave_writes[slave]->expect(expected);
        master.write(address, expected.data, expected.strobe);
    }

    void read(uint64_t address, sctb::axi_response slave_response) {
        const int slave = model.decode(address);
        const auto expected = model.read(address, slave_response);
        responses.hit(response_bin(expected.response));
        master_reads.expect(expected);
        if(slave >= 0) slave_reads[slave]->expect(expected);
        uint64_t data = 0;
        master.read(address, data);
    }

    void concurrent_writes() {
        for(int64_t i = 0; i < n_vectors / 2; i++){
            const uint64_t slave = rng() % slaves;
            targets.hit(slave);
            write(written_address(slave, rng() % written_words), sctb::axi_response::okay);
        }
    }

    void concurrent_reads() {
        for(int64_t i = 0; i < n_vectors / 2; i++){
            const uint64_t slave = rng() % slaves;
            targets.hit(slave);
            read(read_only_address(slave, rng() % read_only_words), sctb::axi_response::okay);
        }
    }

    // the thread that does every read, one job after the other
    void read_thread() {
        while(true){
            while(read_jobs.empty()) clk.wait_cycles(1);
            reading = true;
            const auto job = read_jobs.front();
            read_jobs.pop_front();
            job();
            reading = false;
        }
    }

    void wait_for_reads() {
        while(!read_jobs.empty() || reading) clk.wait_cycles(1);
    }

    axil_crossbar_model &model;
    sctb::axil_master &master;
    std::vector<std::unique_ptr<sctb::axil_responder>> &responders;
    const sctb::clock &clk;
    sc_signal<bool> &reset;
    write_board &master_writes;
    read_board &master_reads;
    std::vector<std::unique_ptr<write_board>> &slave_writes;
    std::vector<std::unique_ptr<read_board>> &slave_reads;
    sctb::coverpoint &targets;
    sctb::coverpoint &responses;
    sctb::covergroup &coverage;
    int64_t n_vectors;
    std::mt19937_64 rng;
    std::deque<std::function<void()>> read_jobs;
    bool reading = false;
};

int sc_main(int argc, char *argv[]) {
    Verilated::commandArgs(argc, argv);
    sctb::init();

    constexpr int64_t default_vectors = 2000;
    const sctb::options options(argc, argv);
    const int64_t n_vectors = options.get_positional_integer(0, default_vectors);

    // the clock and the reset
    sctb::clock clk("clock");
    sc_signal<bool> reset("reset");

    // the device
    Vaxil_crossbar_simplified_shim dut("dut");
    dut.clock(clk.get_signal());
    dut.reset(reset);

    // the interface the device is a slave of, driven, and the ones it drives, answered
    sctb::axil_driver upstream("axil_in0", clk);
    upstream.connect(dut);
    std::vector<std::unique_ptr<sctb::axil_responder>> downstream;
    for(int i = 0; i < slaves; i++){
        downstream.push_back(std::make_unique<sctb::axil_responder>("axil_out" + std::to_string(i), clk));
        downstream.back()->connect(dut);
    }

    // the waveform, written when the command line has --trace=<file>
    sctb::trace trace(options, clk);
    trace.add("reset", reset);
    trace.add(upstream);
    for(auto &responder : downstream) trace.add(*responder);
    trace.add_dut(dut);

    // the checking: the sequence says what the master has to get and every slave has to see, and the monitors of the
    // interfaces hand what was seen to the scoreboards
    axil_crossbar_model model;
    axil_crossbar_sequence::write_board master_writes("master_writes", model, &axil_crossbar_model::compare, clk.get_period());
    axil_crossbar_sequence::read_board master_reads("master_reads", model, &axil_crossbar_model::compare_read, clk.get_period());
    std::vector<std::unique_ptr<axil_crossbar_sequence::write_board>> slave_writes;
    std::vector<std::unique_ptr<axil_crossbar_sequence::read_board>> slave_reads;
    for(int i = 0; i < slaves; i++){
        const std::string name = "slave" + std::to_string(i);
        slave_writes.push_back(std::make_unique<axil_crossbar_sequence::write_board>(name + "_writes", model, &axil_crossbar_model::compare, clk.get_period()));
        slave_reads.push_back(std::make_unique<axil_crossbar_sequence::read_board>(name + "_reads", model, &axil_crossbar_model::compare_read, clk.get_period()));
    }

    sctb::coverpoint targets("target", axil_crossbar_model::target_names());
    sctb::coverpoint responses("response", {"okay", "slverr", "decerr"});
    sctb::covergroup coverage;
    coverage.add(targets);
    coverage.add(responses);

    axil_crossbar_sequence sequence(model, upstream.get_master(), downstream, clk, reset, master_writes, master_reads,
                                    slave_writes, slave_reads, targets, responses, coverage, n_vectors);

    sctb::axil_monitor master_monitor("axil_in0_monitor", upstream.get_bus(), clk);
    master_monitor.add_write_listener(master_writes, &axil_crossbar_sequence::write_board::observe);
    master_monitor.add_read_listener(master_reads, &axil_crossbar_sequence::read_board::observe);

    std::vector<std::unique_ptr<sctb::axil_monitor>> slave_monitors;
    for(int i = 0; i < slaves; i++){
        slave_monitors.push_back(std::make_unique<sctb::axil_monitor>("axil_out" + std::to_string(i) + "_monitor", downstream[i]->get_bus(), clk));
        slave_monitors.back()->add_write_listener(*slave_writes[i], &axil_crossbar_sequence::write_board::observe);
        slave_monitors.back()->add_read_listener(*slave_reads[i], &axil_crossbar_sequence::read_board::observe);
    }

    sctb::spawn("sequence", sequence, &axil_crossbar_sequence::run);

    const int result = sctb::run(sc_time(20, SC_MS));
    dut.final();
    return result;
}
