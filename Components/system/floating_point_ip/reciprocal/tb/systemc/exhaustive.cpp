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

// Exhaustive testbench for fp_reciprocal: every one of the 2^32 inputs, in both signs, NaNs and infinities included.
// The sweep is cut in --runs=<n> equal parts and this process does the part --seed=<i> (1 to n), so that parallel_sim.sh can
// run them at the same time:
//   ./parallel_sim.sh fp_reciprocal_exhaustive 0 24
// The reference is the single precision 1/x of the C++ compiler. A NaN only has to be a NaN, its payload is not checked

#include "Vfp_reciprocal_shim.h"
#include "fp_reciprocal_model.hpp"
#include "sctb/testbench.hpp"

class fp_reciprocal_exhaustive_tb : public sctb::testbench<Vfp_reciprocal_shim> {
public:
    fp_reciprocal_exhaustive_tb(int argc, char *argv[]) : testbench(argc, argv, {{"vectors", "not used, the sweep is the whole input space"},
                                                                                 {"--seed=<i>", "the part of the sweep to do, from 1 to --runs, 1 by default"},
                                                                                 {"--runs=<n>", "the number of parts the sweep is cut in, 1 by default"},
            {"--latency-check", "check the latency, for a pipeline that is not the one of the default parameters"}}) {
        // the sink hands what comes out to the scoreboard
        scoreboard.watch(output);
    }

    void run() override {
        reset_dut(reset_cycles);

        const int64_t runs = opts.get_integer("runs", 1);
        const int64_t part = opts.get_integer("seed", 1) - 1;
        const int64_t input_space = int64_t(1) << 32;
        const int64_t first = input_space * part / runs;
        const int64_t last = input_space * (part + 1) / runs;

        sctb::progress progress(last - first);
        const sc_time start = sc_time_stamp();
        for(int64_t value = first; value < last; value++){
            progress.update(value - first);
            send(static_cast<uint32_t>(value));
        }
        progress.finish();
        sctb::check_throughput(last - first, sc_time_stamp() - start, clk);

        master.idle();
        wait_for_checks(latency + drain_cycles);
        if(opts.has("latency-check")) sctb::check_latency(scoreboard, latency);
        end_test();
    }

private:
    // the user of the input is the destination of fp_reciprocal, it changes at every input to see it follow the right result
    void send(uint32_t value) {
        const auto n = static_cast<uint32_t>(sent++);
        const sctb::axis_beat<> beat = {value, n, n + user_offset, (n & 1) != 0};
        master.write(beat);
        scoreboard.expect({model.reference(value), beat.user, 0, false}, value);
    }

    // clock cycles from an input to its result
    static constexpr int latency = 8;
    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 16;
    static constexpr uint32_t user_offset = 5;

    const fp_reciprocal_model model{};
    sctb::axis_source<> input{*this, "in", 32};
    sctb::axis_sink<> output{*this, "out", 32};
    sctb::axis_master<> &master = input.get_master();
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fp_reciprocal", model, &fp_reciprocal_model::compare};
    int64_t sent = 0;
};

SCTB_MAIN(fp_reciprocal_exhaustive_tb)
