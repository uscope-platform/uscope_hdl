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

#ifndef SCTB_AXIL_MONITOR_HPP
#define SCTB_AXIL_MONITOR_HPP

#include <systemc.h>

#include <deque>
#include <functional>
#include <string>
#include <vector>

#include "sctb/axil/bus.hpp"
#include "sctb/axil/transaction.hpp"
#include "sctb/clocking.hpp"

namespace sctb {

    /// Watches an AXI4-Lite interface and hands its listeners the transactions as wholes, which is what a scoreboard
    /// wants to see. It only looks, so it can be on either side of the device, and on an interface that the testbench
    /// does not drive.
    ///
    /// A write is reported when its response is taken, with the address from the aw channel, the data from the w
    /// channel and the response from b. A read is reported when its data is taken, with the address from ar and the
    /// data from r. The channels of a transaction are matched in the order they arrive. A response nobody asked for
    /// is reported as an error
    class axil_monitor {
    public:
        axil_monitor(const std::string &name, axil_bus &bus, const clock &clk);

        void add_write_listener(std::function<void(const axil_write &)> listener) {write_listeners.push_back(listener);}
        void add_read_listener(std::function<void(const axil_read &)> listener) {read_listeners.push_back(listener);}
        /// The listener is a member function of an object
        template<typename T>
        void add_write_listener(T &object, void (T::*method)(const axil_write &)) {add_write_listener(std::bind(method, &object, std::placeholders::_1));}
        template<typename T>
        void add_read_listener(T &object, void (T::*method)(const axil_read &)) {add_read_listener(std::bind(method, &object, std::placeholders::_1));}

    private:
        struct data_beat {
            uint64_t data;
            uint32_t strobe;
        };

        void sample();
        void error(const std::string &message) const;

        std::string name;
        axil_bus &bus;
        std::vector<std::function<void(const axil_write &)>> write_listeners;
        std::vector<std::function<void(const axil_read &)>> read_listeners;

        // the write address and the write data arrive in either order, they are put together once both are there
        std::deque<uint64_t> write_addresses;
        std::deque<data_beat> write_data;
        std::deque<axil_write> awaiting_response;
        std::deque<uint64_t> read_addresses;
    };

}

#endif //SCTB_AXIL_MONITOR_HPP
