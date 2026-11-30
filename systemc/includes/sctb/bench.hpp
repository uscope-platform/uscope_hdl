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

#ifndef SCTB_BENCH_HPP
#define SCTB_BENCH_HPP

#include <systemc.h>

#include <cstdint>
#include <initializer_list>
#include <string>
#include <vector>

#include "sctb/checker.hpp"
#include "sctb/clocking.hpp"
#include "sctb/coverage.hpp"
#include "sctb/options.hpp"
#include "sctb/trace.hpp"

namespace sctb {

    namespace detail {
        // the first base of bench, so that sctb::init() runs before any object of SystemC is made
        struct startup {
            startup();
        };
    }

    /// What every testbench has: the command line, the clock, the reset and the waveform, with the reset already in
    /// it. A test derives from testbench<Model>, which adds the device, and is a class whose members are the
    /// interfaces, the model and the checks, and whose run() is the test. Nothing has to be passed around, as all of
    /// it is a member of the same object.
    ///
    /// The part that does not need the headers of Verilator, so that the endpoints can take a bench
    class bench : private detail::startup {
    public:
        /// The arguments are the ones the help of the test lists, on top of the options of the library
        bench(int argc, char *argv[], std::initializer_list<help_entry> arguments = {{"vectors", "how many vectors to send, the test has a default"}});
        virtual ~bench() = default;
        bench(const bench &) = delete;
        bench &operator=(const bench &) = delete;

        /// The test, run as a thread once the simulation starts, so it can wait. It ends the simulation with sctb::finish()
        virtual void run() = 0;

        /// The first positional argument of the command line, or the default when there is none
        int64_t vectors(int64_t default_vectors) const {return opts.get_positional_integer(0, default_vectors);}

        /// Holds the reset for a number of cycles and releases it, then waits for settle more cycles. From run() only
        void reset_dut(int64_t cycles = 4, int64_t settle = 0);

        /// Names the stages of the test for the waveform, from the constructor of the test, see trace::define_stages
        void stages(const std::vector<std::string> &names) {waveform.define_stages(names);}
        /// Marks the start of a stage, see trace::stage
        void stage(const std::string &name) {waveform.stage(name);}

        /// Waits until no registered check waits for anything, up to a number of cycles. For a check that has to look
        /// at the totals before the end, like check_latency. From run() only
        void wait_for_checks(int64_t max_cycles);

        /// The end of a test, from run(): waits for the registered checks for up to drain_cycles, finishes them, reports
        /// the coverage and how many results each check looked at, and ends the simulation
        void end_test(int64_t drain_cycles = 0);

        /// Called by the checks made with the bench, which then drains and finishes them
        void add_checker(checker &check) {checks.push_back(&check);}

        /// The model of the device, which the endpoints connect to. testbench<Model> sets it
        const sc_module &device() const;

        const options opts;
        clock clk;
        sc_signal<bool> reset;
        trace waveform;
        /// How long the test may run before it counts as hung, none by default. A test that can hang sets it in its constructor
        sc_time timeout = SC_ZERO_TIME;
        /// The coverpoints made with the bench, which end_test() reports
        covergroup coverage;

    protected:
        void set_device(const sc_module &model) {device_module = &model;}

    private:
        const sc_module *device_module = nullptr;
        std::vector<checker *> checks;
    };

}

#endif //SCTB_BENCH_HPP
