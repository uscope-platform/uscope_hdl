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


// Self checking testbench for fp_add, the reference is the single precision addition of the C++ compiler.
// A NaN only has to be a NaN, its payload is not checked

#include "Vfp_add_shim.h"
#include "fp_add_model.hpp"
#include "sctb/testbench.hpp"

/// Reset, a stream of random operations, wait for the pipeline to empty, then the checks of the totals.
/// The three inputs go in the same cycle, every input is sent and the result it must give is said right after,
/// the scoreboard compares it with what comes out
class fp_add_tb : public sctb::testbench<Vfp_add_shim> {
public:
    fp_add_tb(int argc, char *argv[]) : testbench(argc, argv) {
        // the sink hands what comes out to the scoreboard
        scoreboard.watch(output);
    }

    void run() override {
        reset_dut(reset_cycles);

        sctb::progress progress(n_vectors);
        const sc_time start = sc_time_stamp();
        // the corners first, then the random ones
        const std::vector<fp_add_model::operands> directed = model.directed();
        for(const auto &input : directed) send(input);
        for(int64_t i = 0; i < n_vectors; i++){
            progress.update(i);
            send(model.generate(rng));
        }
        progress.finish();
        sctb::check_throughput(n_vectors + directed.size(), sc_time_stamp() - start, clk);

        a_master.idle();
        b_master.idle();
        operation_master.idle();
        wait_for_checks(latency + drain_cycles);
        sctb::check_latency(scoreboard, latency);
        end_test();
    }

private:
    // the three streams are valid together, fp_add takes them in the same cycle
    void send(const fp_add_model::operands &input) {
        a_master.put(input.a);
        b_master.put(input.b);
        operation_master.put(input.subtract);
        clk.wait_cycles(1);
        input_classes.hit(model.classify(input));
        scoreboard.expect({model.reference(input), input.subtract, 0, false}, (static_cast<uint64_t>(input.a) << 32) | input.b);
    }

    // one for each stage of fp_add: the components, the scaling, the sum, the normalization and the rounding
    static constexpr int latency = 5;
    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 16;

    const fp_add_model model{};
    // the streams going in, driven, and the one coming out, answered
    sctb::axis_source<> input_a{*this, "in_a", 32};
    sctb::axis_source<> input_b{*this, "in_b", 32};
    sctb::axis_source<> input_operation{*this, "operation", 1};
    sctb::axis_sink<> output{*this, "out", 32};
    sctb::axis_master<> &a_master = input_a.get_master();
    sctb::axis_master<> &b_master = input_b.get_master();
    sctb::axis_master<> &operation_master = input_operation.get_master();
    // the sequence says what each input must give
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fp_add", model, &fp_add_model::compare};
    sctb::coverpoint input_classes{*this, "input class", model.get_class_names()};
    const int64_t n_vectors = vectors(10000000);
    std::mt19937_64 rng{1};
};

SCTB_MAIN(fp_add_tb)
