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

// Self checking testbench for fp_reciprocal, the reference is the single precision 1/x of the C++ compiler.
// A NaN only has to be a NaN, its payload is not checked

#include "Vfp_reciprocal_shim.h"
#include "fp_reciprocal_model.hpp"
#include "sctb/testbench.hpp"

/// Reset, the directed corners, a stream of random operands, wait for the pipeline to empty, then the checks of the totals.
/// Every input is sent and the result it must give is said right after, the scoreboard compares it with what comes out
class fp_reciprocal_tb : public sctb::testbench<Vfp_reciprocal_shim> {
public:
    fp_reciprocal_tb(int argc, char *argv[]) : testbench(argc, argv, {{"vectors", "how many random vectors to send, the test has a default"},
                                                                      {"--seed=<n>", "the seed of the random vectors, 1 by default: run several in parallel with different seeds"},
            {"--latency-check", "check the latency, for a pipeline that is not the one of the default parameters"}}) {
        // the sink hands what comes out to the scoreboard
        scoreboard.watch(output);
    }

    void run() override {
        reset_dut(reset_cycles);

        sctb::progress progress(n_vectors);
        const sc_time start = sc_time_stamp();
        const std::vector<uint32_t> directed = model.directed();
        for(uint32_t value : directed) send(value);
        for(int64_t i = 0; i < n_vectors; i++){
            progress.update(i);
            send(model.generate(rng));
        }
        progress.finish();
        sctb::check_throughput(n_vectors + directed.size(), sc_time_stamp() - start, clk);

        master.idle();
        wait_for_checks(latency + drain_cycles);
        if(!opts.has("latency-check")) sctb::check_latency(scoreboard, latency);
        end_test();
    }

private:
    // the user of the input is the destination of fp_reciprocal, it changes at every input to see it follow the right result
    void send(uint32_t value) {
        const auto n = static_cast<uint32_t>(sent++);
        const sctb::axis_beat<> beat = {value, n, n + user_offset, (n & 1) != 0};
        master.write(beat);
        input_classes.hit(model.classify(value));
        scoreboard.expect({model.reference(value), beat.user, 0, false}, value);
    }

    // clock cycles from an input to its result: this is the number of pipeline stages of fp_reciprocal,
    // s0 components, s1 ROM, s2 first iteration (2 clocks), s3 second iteration (2 clocks), candidate, rounding bit
    static constexpr int latency = 8;
    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 16;
    static constexpr uint32_t user_offset = 5;

    const fp_reciprocal_model model{};
    // the stream going in, driven, and the one coming out, answered
    sctb::axis_source<> input{*this, "in", 32};
    sctb::axis_sink<> output{*this, "out", 32};
    sctb::axis_master<> &master = input.get_master();
    // the sequence says what each input must give
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fp_reciprocal", model, &fp_reciprocal_model::compare};
    sctb::coverpoint input_classes{*this, "input class", model.get_class_names()};
    const int64_t n_vectors = vectors(10000000);
    int64_t sent = 0;
    std::mt19937_64 rng{static_cast<uint64_t>(opts.get_integer("seed", 1))};
};

SCTB_MAIN(fp_reciprocal_tb)
