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

// Self checking testbench for axis_fifo: every beat has to come out unchanged and in the order it went in,
// while the sink stalls the output at random

#include <algorithm>
#include <random>
#include <string>
#include <vector>

#include "Vaxis_fifo_shim.h"
#include "sctb/testbench.hpp"

using beat = sctb::axis_beat<uint32_t, uint32_t, uint32_t>;

class axis_fifo_model {
public:

    beat generate(std::mt19937_64 &rng) const {
        beat result;
        result.data = rng();
        result.dest = rng();
        result.user = rng();
        result.tlast = rng() & 1;
        return result;
    }

    /// Empty when the result is the expected one, otherwise what is wrong with it
    std::string compare(const beat &expected, const beat &actual, uint64_t input) const {
        // a FIFO carries every field through untouched
        if(actual.data != expected.data) return sctb::format("data is 0x%08x, expected 0x%08x", actual.data, expected.data);
        if(actual.dest != expected.dest) return sctb::format("dest is 0x%08x, expected 0x%08x", actual.dest, expected.dest);
        if(actual.user != expected.user) return sctb::format("user is 0x%08x, expected 0x%08x", actual.user, expected.user);
        if(actual.tlast != expected.tlast) return sctb::format("tlast is %d, expected %d", actual.tlast, expected.tlast);
        return {};
    }
};

class axis_fifo_tb : public sctb::testbench<Vaxis_fifo_shim> {
public:
    axis_fifo_tb(int argc, char *argv[]) : testbench(argc, argv) {
        std::vector<std::string> names = {"reset", "gapped_input", "gapped_drain", "drain"};
        for(int phase = 0; phase < ready_phases; phase++) names.push_back(ready_stage(phase));
        stages(names);
        // the sink hands what comes out to the scoreboard
        scoreboard.watch(output);
    }

    void run() override {
        stage("reset");
        reset_dut(reset_cycles, 10);
        stage("gapped_input");
        run_without_backpressure();
        sctb::progress progress(n_vectors);
        // the sink is ready 10% of the time for the first tenth of the vectors, 20% for the next one, up to always
        const int64_t phase_vectors = std::max<int64_t>(1, n_vectors / ready_phases);
        for(int64_t i = 0; i < n_vectors; i++){
            if(i % phase_vectors == 0 && i / phase_vectors < ready_phases) {
                slave.set_ready_probability(static_cast<double>(i / phase_vectors + 1) / ready_phases);
                stage(ready_stage(static_cast<int>(i / phase_vectors)));
            }
            progress.update(i);
            auto in = model.generate(rng);
            master.write(in);
            scoreboard.expect(in, in.data);
        }
        progress.finish();

        stage("drain");
        master.idle();
        end_test(drain_cycles);
    }

private:
    static std::string ready_stage(int phase) {return sctb::format("ready_%d_percent", 10 * (phase + 1));}

    /// Beats that arrive with gaps between them, to an output that is always ready and a FIFO that is empty: each one
    /// has to go through without waiting, so it comes out one cycle after it went in. A FIFO that parks every beat in
    /// its memory first would take two, and leave the output idle for a cycle between beats that are close together
    void run_without_backpressure() {
        slave.set_ready_probability(1.0);
        for(int64_t i = 0; i < directed_vectors; i++){
            auto in = model.generate(rng);
            master.write(in);
            scoreboard.expect(in, in.data);
            // from no gap at all to a few idle cycles
            master.idle(static_cast<int64_t>(rng() % 4));
        }
        stage("gapped_drain");
        master.idle();
        wait_for_checks(drain_cycles);
        sctb::check_latency(scoreboard, 1);
    }

    static constexpr int directed_vectors = 200;
    static constexpr int reset_cycles = 4;
    static constexpr int ready_phases = 10;
    // the most the sink needs to empty a full FIFO, with room to spare. The drain stops as soon as nothing is pending
    static constexpr int drain_cycles = 200;

    const axis_fifo_model model;
    // the stream going in, driven, and the one coming out, answered
    sctb::axis_source<uint32_t, uint32_t, uint32_t> input{*this, "in", 32};
    sctb::axis_sink<uint32_t, uint32_t, uint32_t> output{*this, "out", 32, 0.5};
    sctb::axis_master<uint32_t, uint32_t, uint32_t> &master = input.get_master();
    sctb::axis_slave<uint32_t, uint32_t, uint32_t> &slave = output.get_slave();
    // the sequence says what each input must give
    sctb::scoreboard<beat> scoreboard{*this, "axis_fifo", model, &axis_fifo_model::compare};
    const int64_t n_vectors = vectors(100000);
    std::mt19937_64 rng{1};
};

SCTB_MAIN(axis_fifo_tb)
