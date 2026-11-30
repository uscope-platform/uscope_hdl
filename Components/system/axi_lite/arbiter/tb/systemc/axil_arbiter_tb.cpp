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

// Self checking testbench for axil_arbiter: three sctb::axil_master, through the arbiter and axil_crossbar_simplified,
// to 8 sctb::axil_slave. The slave n is at the address n << 28, an address from 0x80000000 up is not a slave. The odd
// slaves only take the write address once the write data is there, which the shim does in front of them.
//
// All the masters write and read at the same time, all the time, so they are always fighting for the bus. Each master
// has words of its own in every slave, so what it reads back does not depend on the order the arbiter picked:
//   * every master has to get the answer of its own transactions, in its order: a scoreboard per master
//   * every slave has to see exactly the transactions that were sent to it, each once, in whatever order the masters
//     were let through: a check per slave that does not look at the order
//   * an address that is not a slave is answered with DECERR and no slave sees it
//   * no master waits forever: the longest a transaction of each master took is printed and checked against a bound
//
// Now and then a random slave stops answering for a few cycles, so a master has to keep offering a transaction while
// the others ask for the bus too, and the masters wait a random few cycles between their transactions, so that they
// arrive at any time, also while another one is waiting for a slave.
//
// A signal of SystemC can only be driven by one thread, so every master has a thread for its writes and one for its
// reads. The reads first read words that are filled before the test and that nobody writes, and once the writes of
// their master are over they read back everything it wrote.

#include <algorithm>
#include <cstdint>
#include <map>
#include <memory>
#include <random>
#include <string>
#include <vector>

#include "Vaxil_arbiter_shim.h"
#include "sctb/axil.hpp"
#include "sctb/checks.hpp"
#include "sctb/clocking.hpp"
#include "sctb/coverage.hpp"
#include "sctb/options.hpp"
#include "sctb/report.hpp"
#include "sctb/run.hpp"
#include "sctb/scoreboard.hpp"
#include "sctb/trace.hpp"
#include "sctb/verilator.hpp"

constexpr int masters = 3;
constexpr int slaves = 8;
// in every slave, the words a master writes and the ones it only reads
constexpr int words_per_master = 8;
// the longest a single transaction may take, in clock cycles. With round robin a transaction waits for at most one of
// every other master, and one transaction takes up to about 20 cycles with all the register stages and the stalls
constexpr int64_t latency_bound = 64;

uint64_t written_address(int slave, int master, int word) {return uint64_t(slave) << 28 | uint64_t(master * words_per_master + word) << 2;}
uint64_t read_only_address(int slave, int master, int word) {return uint64_t(slave) << 28 | uint64_t((masters + master) * words_per_master + word) << 2;}
int decode(uint64_t address) {return address < (uint64_t(slaves) << 28) ? static_cast<int>(address >> 28) : -1;}

/// What the slaves hold. The words of every master are its own, so the model does not depend on the order of the masters
class axil_arbiter_model {
public:
    sctb::axil_write write(uint64_t address, uint32_t data, uint32_t strobe) {
        sctb::axil_write result;
        result.address = address;
        result.data = data;
        result.strobe = strobe;
        result.response = decode(address) >= 0 ? sctb::axi_response::okay : sctb::axi_response::decerr;
        if(result.response == sctb::axi_response::okay) {
            uint32_t mask = 0;
            for(int byte = 0; byte < 4; byte++) if(strobe & (1u << byte)) mask |= 0xffu << (8 * byte);
            memory[address] = (memory[address] & ~mask) | (data & mask);
        }
        return result;
    }

    sctb::axil_read read(uint64_t address) {
        sctb::axil_read result;
        result.address = address;
        result.response = decode(address) >= 0 ? sctb::axi_response::okay : sctb::axi_response::decerr;
        result.data = result.response == sctb::axi_response::okay ? memory[address] : 0;
        return result;
    }

    void poke(uint64_t address, uint32_t data) {memory[address] = data;}

    std::string compare(const sctb::axil_write &expected, const sctb::axil_write &actual) const {return sctb::compare(expected, actual);}
    std::string compare_read(const sctb::axil_read &expected, const sctb::axil_read &actual) const {
        sctb::axil_read wanted = expected;
        if(expected.response != sctb::axi_response::okay) wanted.data = actual.data;
        return sctb::compare(wanted, actual);
    }

private:
    std::map<uint64_t, uint32_t> memory;
};

/// What a slave has to see, in any order: every transaction that is expected has to come exactly once
class unordered_check {
public:
    explicit unordered_check(std::string name) : name(std::move(name)) {}

    void expect_write(const sctb::axil_write &write) {writes.push_back(write);}
    void expect_read(uint64_t address) {reads.push_back(address);}

    void observe_write(const sctb::axil_write &write) {
        const auto found = std::find_if(writes.begin(), writes.end(), [&](const sctb::axil_write &expected) {return sctb::compare(expected, write).empty();});
        if(found == writes.end()) {
            sctb::reporter::instance().error(sctb::format("[%s] a write to %s that nobody sent, or that came twice", name.c_str(), sctb::hex(write.address, 8).c_str()));
            return;
        }
        writes.erase(found);
    }

    void observe_read(const sctb::axil_read &read) {
        const auto found = std::find(reads.begin(), reads.end(), read.address);
        if(found == reads.end()) {
            sctb::reporter::instance().error(sctb::format("[%s] a read of %s that nobody sent, or that came twice", name.c_str(), sctb::hex(read.address, 8).c_str()));
            return;
        }
        reads.erase(found);
    }

    void finish() const {
        if(!writes.empty() || !reads.empty()) {
            sctb::reporter::instance().error(sctb::format("[%s] %zu writes and %zu reads never arrived", name.c_str(), writes.size(), reads.size()));
        }
    }

private:
    std::string name;
    std::vector<sctb::axil_write> writes;
    std::vector<uint64_t> reads;
};

using write_board = sctb::scoreboard<sctb::axil_write>;
using read_board = sctb::scoreboard<sctb::axil_read>;

/// The traffic of one master: a thread for its writes and one for its reads
class master_traffic {
public:
    master_traffic(int index, axil_arbiter_model &model, sctb::axil_master &master, const sctb::clock &clk,
                   write_board &writes, read_board &reads, std::vector<std::unique_ptr<unordered_check>> &slave_checks,
                   sctb::coverpoint &targets, int64_t n_vectors) :
        index(index), model(model), master(master), clk(clk), writes(writes), reads(reads), slave_checks(slave_checks),
        targets(targets), n_vectors(n_vectors), rng(100 + index) {}

    void run_writes() {
        for(int64_t i = 0; i < n_vectors; i++){
            // one write in 20 to an address that is not a slave
            const bool unmapped = rng() % 20 == 0;
            const int slave = unmapped ? slaves + static_cast<int>(rng() % 8) : static_cast<int>(rng() % slaves);
            const uint64_t address = written_address(slave, index, static_cast<int>(rng() % words_per_master));
            write(address, static_cast<uint32_t>(rng()), static_cast<uint32_t>(rng() % 16));
            master.idle(static_cast<int64_t>(rng() % 6));
        }
        writes_done = true;
    }

    void run_reads() {
        for(int64_t i = 0; i < n_vectors; i++){
            const bool unmapped = rng() % 20 == 0;
            const int slave = unmapped ? slaves + static_cast<int>(rng() % 8) : static_cast<int>(rng() % slaves);
            read(read_only_address(slave, index, static_cast<int>(rng() % words_per_master)));
            master.idle(static_cast<int64_t>(rng() % 6));
        }
        // everything this master wrote, read back once its writes are over
        while(!writes_done) clk.wait_cycles(1);
        for(int slave = 0; slave < slaves; slave++){
            for(int word = 0; word < words_per_master; word++) read(written_address(slave, index, word));
        }
        reads_done = true;
    }

    bool done() const {return writes_done && reads_done;}

private:
    // the scoreboards are told what the master has to get and the slave has to see before it is sent
    void write(uint64_t address, uint32_t data, uint32_t strobe) {
        const int slave = decode(address);
        targets.hit(slave >= 0 ? slave : slaves);
        const auto expected = model.write(address, data, strobe);
        writes.expect(expected);
        if(slave >= 0) slave_checks[slave]->expect_write(expected);
        master.write(address, data, strobe);
    }

    void read(uint64_t address) {
        const int slave = decode(address);
        targets.hit(slave >= 0 ? slave : slaves);
        reads.expect(model.read(address));
        if(slave >= 0) slave_checks[slave]->expect_read(address);
        uint64_t data = 0;
        master.read(address, data);
    }

    int index;
    axil_arbiter_model &model;
    sctb::axil_master &master;
    const sctb::clock &clk;
    write_board &writes;
    read_board &reads;
    std::vector<std::unique_ptr<unordered_check>> &slave_checks;
    sctb::coverpoint &targets;
    int64_t n_vectors;
    std::mt19937_64 rng;
    bool writes_done = false;
    bool reads_done = false;
};

int sc_main(int argc, char *argv[]) {
    Verilated::commandArgs(argc, argv);
    sctb::init();

    constexpr int64_t default_vectors = 1000;
    const sctb::options options(argc, argv);
    const int64_t n_vectors = options.get_positional_integer(0, default_vectors);

    sctb::clock clk("clock");
    sc_signal<bool> reset("reset");

    Vaxil_arbiter_shim dut("dut");
    dut.clock(clk.get_signal());
    dut.reset(reset);

    std::vector<std::unique_ptr<sctb::axil_driver>> upstream;
    for(int k = 0; k < masters; k++){
        upstream.push_back(std::make_unique<sctb::axil_driver>("axil_in" + std::to_string(k), clk));
        upstream.back()->connect(dut);
    }
    std::vector<std::unique_ptr<sctb::axil_responder>> downstream;
    std::mt19937_64 setup_rng(1);
    for(int i = 0; i < slaves; i++){
        downstream.push_back(std::make_unique<sctb::axil_responder>("axil_out" + std::to_string(i), clk));
        downstream.back()->connect(dut);
        downstream.back()->get_slave().set_latency(static_cast<uint32_t>(setup_rng() % 4));
    }

    sctb::trace trace(options, clk);
    trace.add("reset", reset);
    for(auto &driver : upstream) trace.add(*driver);
    for(auto &responder : downstream) trace.add(*responder);
    trace.add_dut(dut);

    axil_arbiter_model model;

    // the words that are only read, in every slave and for every master
    for(int slave = 0; slave < slaves; slave++){
        for(int k = 0; k < masters; k++){
            for(int word = 0; word < words_per_master; word++){
                const uint64_t address = read_only_address(slave, k, word);
                const auto data = static_cast<uint32_t>(setup_rng());
                downstream[slave]->get_slave().poke(address, data);
                model.poke(address, data);
            }
        }
    }

    std::vector<std::unique_ptr<write_board>> master_writes;
    std::vector<std::unique_ptr<read_board>> master_reads;
    std::vector<std::unique_ptr<sctb::axil_monitor>> master_monitors;
    for(int k = 0; k < masters; k++){
        const std::string name = "master" + std::to_string(k);
        master_writes.push_back(std::make_unique<write_board>(name + "_writes", model, &axil_arbiter_model::compare, clk.get_period()));
        master_reads.push_back(std::make_unique<read_board>(name + "_reads", model, &axil_arbiter_model::compare_read, clk.get_period()));
        master_monitors.push_back(std::make_unique<sctb::axil_monitor>("axil_in" + std::to_string(k) + "_monitor", upstream[k]->get_bus(), clk));
        master_monitors.back()->add_write_listener(*master_writes.back(), &write_board::observe);
        master_monitors.back()->add_read_listener(*master_reads.back(), &read_board::observe);
    }

    std::vector<std::unique_ptr<unordered_check>> slave_checks;
    std::vector<std::unique_ptr<sctb::axil_monitor>> slave_monitors;
    for(int i = 0; i < slaves; i++){
        slave_checks.push_back(std::make_unique<unordered_check>("slave" + std::to_string(i)));
        slave_monitors.push_back(std::make_unique<sctb::axil_monitor>("axil_out" + std::to_string(i) + "_monitor", downstream[i]->get_bus(), clk));
        slave_monitors.back()->add_write_listener(*slave_checks.back(), &unordered_check::observe_write);
        slave_monitors.back()->add_read_listener(*slave_checks.back(), &unordered_check::observe_read);
    }

    std::vector<std::string> target_names;
    for(int i = 0; i < slaves; i++) target_names.push_back("slave" + std::to_string(i));
    target_names.push_back("unmapped");
    sctb::coverpoint targets("target", target_names);
    sctb::covergroup coverage;
    coverage.add(targets);

    std::vector<std::unique_ptr<master_traffic>> traffic;
    for(int k = 0; k < masters; k++){
        traffic.push_back(std::make_unique<master_traffic>(k, model, upstream[k]->get_master(), clk, *master_writes[k], *master_reads[k],
                                                           slave_checks, targets, n_vectors));
    }

    sctb::spawn("sequence", [&] {
        sctb::reset_sequence(reset, clk, 4);
        clk.wait_cycles(10);
        for(int k = 0; k < masters; k++){
            sctb::spawn("master" + std::to_string(k) + "_writes", *traffic[k], &master_traffic::run_writes);
            sctb::spawn("master" + std::to_string(k) + "_reads", *traffic[k], &master_traffic::run_reads);
        }
        // a random slave stops answering for 1 to 6 cycles, every 0 to 10 cycles
        std::mt19937_64 stall_rng(7);
        while(!std::all_of(traffic.begin(), traffic.end(), [](const auto &t) {return t->done();})) {
            auto &slave = downstream[stall_rng() % slaves]->get_slave();
            slave.set_hung(true);
            clk.wait_cycles(1 + static_cast<int64_t>(stall_rng() % 6));
            slave.set_hung(false);
            clk.wait_cycles(static_cast<int64_t>(stall_rng() % 11));
        }

        const int64_t drain_cycles = 200;
        for(int k = 0; k < masters; k++){
            sctb::drain(*master_writes[k], clk, drain_cycles);
            sctb::drain(*master_reads[k], clk, drain_cycles);
        }
        for(int k = 0; k < masters; k++){
            master_writes[k]->finish();
            master_reads[k]->finish();
            // nobody waits forever: the longest transaction of every master is bounded
            const int64_t worst_write = master_writes[k]->get_max_latency();
            const int64_t worst_read = master_reads[k]->get_max_latency();
            printf("master%d: %lld writes, %lld reads, longest write %lld cycles, longest read %lld cycles\n", k,
                   static_cast<long long>(master_writes[k]->get_checked()), static_cast<long long>(master_reads[k]->get_checked()),
                   static_cast<long long>(worst_write), static_cast<long long>(worst_read));
            if(worst_write > latency_bound || worst_read > latency_bound) {
                sctb::reporter::instance().error(sctb::format("[master%d] a transaction took longer than %lld cycles", k, static_cast<long long>(latency_bound)));
            }
        }
        for(auto &check : slave_checks) check->finish();
        coverage.report();
        sctb::finish();
    });

    const int result = sctb::run(sc_time(100, SC_MS));
    dut.final();
    return result;
}
