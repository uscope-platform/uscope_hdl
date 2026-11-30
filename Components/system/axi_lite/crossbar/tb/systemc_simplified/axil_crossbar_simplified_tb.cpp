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
#include <random>
#include <string>
#include <vector>

#include "Vaxil_crossbar_simplified_shim.h"
#include "sctb/testbench.hpp"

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

class axil_crossbar_simplified_tb : public sctb::testbench<Vaxil_crossbar_simplified_shim> {
public:
    axil_crossbar_simplified_tb(int argc, char *argv[]) : testbench(argc, argv) {
        // the monitor of every slave hands what the slave saw to a write and a read scoreboard of its own
        for(int i = 0; i < slaves; i++){
            slave_boards.emplace(*this, "slave" + std::to_string(i), model, &axil_crossbar_model::compare,
                                 &axil_crossbar_model::compare_read, downstream[i]);
        }
        timeout = sc_time(20, SC_MS);
    }

    void run() override {
        reset_dut(4, 10);
        sctb::spawn("reads", [this] {read_thread();});

        // the words that are only read, so that the reads that run alongside the writes have something to check
        for(int slave = 0; slave < slaves; slave++){
            for(int word = 0; word < read_only_words; word++){
                const uint64_t address = read_only_address(slave, word);
                const auto data = static_cast<uint32_t>(rng());
                downstream[slave].get_slave().poke(address, data);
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
        for(auto &responder : downstream){
            responder.get_slave().set_latency(static_cast<uint32_t>(rng() % 4));
            responder.get_slave().set_response(sctb::axi_response::okay);
        }
        read_jobs.push_back([this] {concurrent_reads();});
        concurrent_writes();
        wait_for_reads();

        // 3. an address that is not a slave
        for(int i = 0; i < 20; i++) one_at_a_time(uint64_t(slaves + rng() % 8) << 28 | uint64_t(rng() % written_words) << 2);

        // everything that was sent has to have come out
        end_test(200);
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
            downstream[slave].get_slave().set_latency(static_cast<uint32_t>(rng() % 4));
            downstream[slave].get_slave().set_response(slave_response);
        }
        if(rng() % 3 != 0) {
            write(address, slave_response);
        } else {
            read_jobs.push_back([this, address, slave_response] {read(address, slave_response);});
            wait_for_reads();
        }
        if(slave >= 0) downstream[slave].get_slave().set_response(sctb::axi_response::okay);
    }

    // the scoreboards are told what the master has to get and the slave has to see before it is sent
    void write(uint64_t address, sctb::axi_response slave_response) {
        const int slave = model.decode(address);
        const auto expected = model.write(address, static_cast<uint32_t>(rng()), rng() % 16, slave_response);
        responses.hit(response_bin(expected.response));
        master_boards.writes.expect(expected);
        if(slave >= 0) slave_boards[slave].writes.expect(expected);
        master.write(address, expected.data, expected.strobe);
    }

    void read(uint64_t address, sctb::axi_response slave_response) {
        const int slave = model.decode(address);
        const auto expected = model.read(address, slave_response);
        responses.hit(response_bin(expected.response));
        master_boards.reads.expect(expected);
        if(slave >= 0) slave_boards[slave].reads.expect(expected);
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

    axil_crossbar_model model;
    // the interface the device is a slave of, driven, and the ones it drives, answered
    sctb::axil_driver upstream{*this, "axil_in0"};
    sctb::array<sctb::axil_responder> downstream{*this, "axil_out", slaves};
    sctb::axil_master &master = upstream.get_master();
    // the sequence says what the master has to get and every slave has to see, the monitors of the interfaces hand
    // what was seen to the scoreboards
    sctb::axil_boards master_boards{*this, "master", model, &axil_crossbar_model::compare, &axil_crossbar_model::compare_read, upstream};
    sctb::array<sctb::axil_boards> slave_boards;
    sctb::coverpoint targets{*this, "target", axil_crossbar_model::target_names()};
    sctb::coverpoint responses{*this, "response", {"okay", "slverr", "decerr"}};
    const int64_t n_vectors = vectors(2000);
    std::mt19937_64 rng{1};
    std::deque<std::function<void()>> read_jobs;
    bool reading = false;
};

SCTB_MAIN(axil_crossbar_simplified_tb)
