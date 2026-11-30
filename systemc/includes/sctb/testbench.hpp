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

#ifndef SCTB_TESTBENCH_HPP
#define SCTB_TESTBENCH_HPP

// The one header a test includes, after the one of its model: the bench and the whole library

#include <systemc.h>

#include <initializer_list>

#include "verilated.h"

#include "sctb/array.hpp"
#include "sctb/axi.hpp"
#include "sctb/axil.hpp"
#include "sctb/axis.hpp"
#include "sctb/bench.hpp"
#include "sctb/bus_boards.hpp"
#include "sctb/checks.hpp"
#include "sctb/clocking.hpp"
#include "sctb/coverage.hpp"
#include "sctb/options.hpp"
#include "sctb/progress.hpp"
#include "sctb/report.hpp"
#include "sctb/run.hpp"
#include "sctb/scoreboard.hpp"
#include "sctb/trace.hpp"
#include "sctb/unordered_board.hpp"
#include "sctb/verilator.hpp"

namespace sctb {

    namespace detail {
        // the first base of testbench, so that Verilator has the command line before the model is made
        struct verilator_startup {
            verilator_startup(int argc, char *argv[]) {Verilated::commandArgs(argc, argv);}
        };
    }

    /// The bench with the device: the model of Verilator, called dut, with its clock and reset ports connected and
    /// its signals in the waveform. The shim has to have the ports clock and reset.
    ///
    ///     class my_tb : public sctb::testbench<Vmy_shim> {
    ///     public:
    ///         using testbench::testbench;
    ///         void run() override {reset_dut(); ... end_test(drain_cycles);}
    ///     private:
    ///         sctb::axis_source<> input{*this, "in", 32};
    ///     };
    ///     SCTB_MAIN(my_tb)
    template<typename Model>
    class testbench : private detail::verilator_startup, public bench {
    public:
        testbench(int argc, char *argv[], std::initializer_list<help_entry> arguments = {{"vectors", "how many vectors to send, the test has a default"}}) :
            verilator_startup(argc, argv), bench(argc, argv, arguments), dut("dut") {
            dut.clock(clk.get_signal());
            dut.reset(reset);
            set_device(dut);
            waveform.add_dut(dut);
        }

        /// Runs the test: run() as a thread, until it calls sctb::finish() or the timeout passes. Returns the exit code
        int execute() {
            spawn("sequence", [this] {run();});
            const int result = sctb::run(timeout);
            dut.final();
            return result;
        }

        Model dut;
    };

}

/// The sc_main of a test, whose class derives from sctb::testbench and has a constructor that takes argc and argv
#define SCTB_MAIN(test_class) \
    int sc_main(int argc, char *argv[]) { \
        test_class test_instance(argc, argv); \
        return test_instance.execute(); \
    }

#endif //SCTB_TESTBENCH_HPP
