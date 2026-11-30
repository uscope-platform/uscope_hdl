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

#ifndef SCTB_BUS_BOARDS_HPP
#define SCTB_BUS_BOARDS_HPP

#include <functional>
#include <string>
#include <utility>

#include "sctb/axi/monitor.hpp"
#include "sctb/axi/transaction.hpp"
#include "sctb/axil/monitor.hpp"
#include "sctb/axil/transaction.hpp"
#include "sctb/bench.hpp"
#include "sctb/scoreboard.hpp"
#include "sctb/unordered_board.hpp"

namespace sctb {

    /// The checks of a memory mapped interface: a monitor on it, and a board of its writes and one of its reads that
    /// the monitor hands what it sees. Both boards are registered with the bench, as <name>_writes and <name>_reads,
    /// and the test says what each one has to expect:
    ///
    ///     sctb::axil_boards slave_boards{*this, "slave", model, &model_type::compare, &model_type::compare_read, responder};
    ///     slave_boards.writes.expect(...);
    ///
    /// The boards are scoreboards, which want the transactions in order, or unordered_boards, which take them in any order
    template<typename write_board_type, typename read_board_type, typename monitor_type>
    class bus_boards {
    public:
        /// The comparisons are given as to the boards, here member functions of the model. The endpoint is the driver
        /// or the responder of the interface that is watched
        template<typename model_type, typename write_compare_type, typename read_compare_type, typename endpoint_type>
        bus_boards(bench &tb, const std::string &name, const model_type &model, write_compare_type compare_write,
                   read_compare_type compare_read, endpoint_type &watched) :
            writes(tb, name + "_writes", model, compare_write),
            reads(tb, name + "_reads", model, compare_read),
            monitor(name + "_monitor", watched.get_bus(), tb.clk) {
            monitor.add_write_listener([this](const auto &write) {if(!condition || condition()) writes.observe(write);});
            monitor.add_read_listener([this](const auto &read) {if(!condition || condition()) reads.observe(read);});
        }
        bus_boards(const bus_boards &) = delete;
        bus_boards &operator=(const bus_boards &) = delete;

        /// The transactions are only handed to the boards while the condition holds, for a part of a test where what
        /// reaches the interface can not be expected
        void only_when(std::function<bool()> check_condition) {condition = std::move(check_condition);}

        write_board_type writes;
        read_board_type reads;

    private:
        monitor_type monitor;
        std::function<bool()> condition;
    };

    using axil_boards = bus_boards<scoreboard<axil_write>, scoreboard<axil_read>, axil_monitor>;
    using axi_boards = bus_boards<scoreboard<axi_write>, scoreboard<axi_read>, axi_monitor>;
    /// For an interface that sees the transactions in an order that depends on a choice of the device
    using axil_unordered_boards = bus_boards<unordered_board<axil_write>, unordered_board<axil_read>, axil_monitor>;
    using axi_unordered_boards = bus_boards<unordered_board<axi_write>, unordered_board<axi_read>, axi_monitor>;

}

#endif //SCTB_BUS_BOARDS_HPP
