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

// Self checking testbench for axil_crossbar with one master and 8 slaves, played by sctb::axil_master and
// sctb::axil_slave. The slave n is at the address n << 28, an address from 0x80000000 up is not a slave.
//
// What the crossbar has to do is written down in the model, as the RTL does not say it:
//   * a write or a read goes to the slave the address says, with the address, the data and the strobe unchanged, and
//     only to that one. A monitor on every slave hands what the slave saw to a scoreboard
//   * what the slave answers goes back to the master. A monitor on the master hands what it got to a scoreboard
//   * an address that is not a slave is answered by the crossbar with DECERR, and no slave sees it

#include <cstdint>
#include <map>
#include <random>
#include <string>
#include <vector>

#include "Vaxil_crossbar_shim.h"
#include "sctb/testbench.hpp"

constexpr int slaves = 8;

/// What the crossbar has to do to a transaction: it goes to the slave of its address, whose answer is the answer of
/// the master, and an address without a slave is answered with DECERR. The model also holds what the slaves have
/// in their memories
class axil_crossbar_model {
public:
    /// The slave an address is in, or -1 when there is none
    int decode(uint64_t address) const {return address < (uint64_t(slaves) << 28) ? static_cast<int>(address >> 28) : -1;}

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

class axil_crossbar_tb : public sctb::testbench<Vaxil_crossbar_shim> {
public:
    axil_crossbar_tb(int argc, char *argv[]) : testbench(argc, argv) {
        // the monitor of every slave hands what the slave saw to a write and a read scoreboard of its own
        for(int i = 0; i < slaves; i++){
            slave_boards.emplace(*this, "slave" + std::to_string(i), model, &axil_crossbar_model::compare,
                                 &axil_crossbar_model::compare_read, downstream[i]);
        }
        timeout = sc_time(20, SC_MS);
    }

    void run() override {
        reset_dut(4, 10);

        sctb::progress progress(n_vectors);
        for(int64_t i = 0; i < n_vectors; i++){
            progress.update(i);
            // 16 words in each slave, so that the same one is written and read over and over
            transaction(uint64_t(rng() % slaves) << 28 | uint64_t(rng() % 16) << 2);
        }
        progress.finish();

        // an address that is not a slave
        for(int i = 0; i < 10; i++) transaction(uint64_t(slaves + rng() % 8) << 28 | uint64_t(rng() % 16) << 2);

        // everything that was sent has to have come out
        end_test(200);
    }

private:
    // a write or a read, the scoreboards are told what the master has to get and the slave has to see before it is sent
    void transaction(uint64_t address) {
        const int slave = model.decode(address);
        targets.hit(slave >= 0 ? slave : slaves);
        if(rng() % 3 != 0) {
            const auto expected = model.write(address, static_cast<uint32_t>(rng()), rng() % 16);
            master_boards.writes.expect(expected);
            if(slave >= 0) slave_boards[slave].writes.expect(expected);
            master.write(address, expected.data, expected.strobe);
        } else {
            const auto expected = model.read(address);
            master_boards.reads.expect(expected);
            if(slave >= 0) slave_boards[slave].reads.expect(expected);
            uint64_t data = 0;
            master.read(address, data);
        }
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
    const int64_t n_vectors = vectors(2000);
    std::mt19937_64 rng{1};
};

SCTB_MAIN(axil_crossbar_tb)
