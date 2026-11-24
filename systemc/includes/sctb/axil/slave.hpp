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

#ifndef SCTB_AXIL_SLAVE_HPP
#define SCTB_AXIL_SLAVE_HPP

#include <systemc.h>

#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <vector>

#include "sctb/axil/bus.hpp"
#include "sctb/axil/transaction.hpp"
#include "sctb/clocking.hpp"

namespace sctb {

    /// Answers an AXI4-Lite interface that the device drives: the counterpart of axil_master. It takes the address
    /// and the data of a write, in either order, answers it, and returns the data of a memory that starts as all zeros
    /// and holds what was written to it. One write and one read are in flight at a time, the two directions are independent.
    ///
    /// What the slave does is set by the test while it runs: it can be told to go silent, to take longer to answer, or
    /// to answer with an error, which is how a test plays a slave that misbehaves
    class axil_slave {
    public:
        axil_slave(const std::string &name, axil_bus &bus, const clock &clk);

        /// While it is on, the slave raises no ready and no valid, as a slave that has hung does. What it has already
        /// accepted is kept, and the transaction goes on when it is turned off
        void set_hung(bool hung) {is_hung = hung;}
        /// Cycles between a write being taken and its response, and between a read address and the data. 1 by default
        void set_latency(uint32_t cycles) {latency = cycles;}
        /// The response of the transactions that come next, which is okay by default. An answer other than okay does not change the memory
        void set_response(axi_response response) {answer = response;}

        /// Called with the write once its address and data are in, and with the read request in the cycle its address is
        /// taken, so the data and the response of a read are not there yet. The axil_monitor has the whole transactions
        void add_write_listener(std::function<void(const axil_write &)> listener) {write_listeners.push_back(listener);}
        void add_read_listener(std::function<void(const axil_read &)> listener) {read_listeners.push_back(listener);}

        /// The memory, by the address of a word of the width of the bus. Nothing is checked against its size, it is sparse
        uint64_t peek(uint64_t address) const;
        void poke(uint64_t address, uint64_t data);

    private:
        void step();
        void step_write();
        void step_read();

        axil_bus &bus;
        uint32_t bytes;
        bool is_hung = false;
        uint32_t latency = 1;
        axi_response answer = axi_response::okay;
        std::map<uint64_t, uint64_t> memory;
        std::vector<std::function<void(const axil_write &)>> write_listeners;
        std::vector<std::function<void(const axil_read &)>> read_listeners;

        // the address and the data of a write are taken independently, the write is done when both are in
        bool have_address = false;
        bool have_data = false;
        bool responding = false;
        axil_write current_write;
        axi_response write_answer = axi_response::okay;
        uint32_t write_wait = 0;

        bool reading = false;
        axil_read current_read;
        axi_response read_answer = axi_response::okay;
        uint32_t read_wait = 0;
    };

}

#endif //SCTB_AXIL_SLAVE_HPP
