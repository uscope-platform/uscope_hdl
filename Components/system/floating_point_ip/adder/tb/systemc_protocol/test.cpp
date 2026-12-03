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


// Protocol testbench of fp_add: ready and valid. The results are the ones of the random testbench, what is tested here is
// that they still come out, in order and once, when the consumer is not always ready and the inputs are not valid every
// cycle. The phases go from a consumer that is hardly ever ready to a producer that is hardly ever valid.
// Checked in every cycle:
// - the ready of the three inputs is the ready of the output, as the inputs are taken together
// - the output holds its valid and its data while it is not accepted
// Checked on the results:
// - none is lost, repeated or out of order, and none comes out when nothing went in

#include "Vfp_add_shim.h"
#include "fp_add_model.hpp"
#include "sctb/testbench.hpp"

class fp_add_protocol_tb : public sctb::testbench<Vfp_add_shim> {
public:
    fp_add_protocol_tb(int argc, char *argv[]) : testbench(argc, argv) {
        // the sink hands what comes out to the scoreboard
        scoreboard.watch(output);
        sctb::spawn_every_cycle("protocol_check", clk, *this, &fp_add_protocol_tb::check_protocol);
    }

    void run() override {
        reset_dut(reset_cycles);
        checking = true;

        sctb::progress progress(n_vectors);
        const int64_t phase_vectors = n_vectors / static_cast<int64_t>(phases.size());
        int64_t sent = 0;
        for(const phase &current : phases){
            output.get_slave().set_ready_probability(current.ready_probability);
            for(int64_t i = 0; i < phase_vectors; i++){
                progress.update(sent++);
                send(model.generate(rng), current);
            }
        }
        progress.finish();

        idle_inputs();
        // let the consumer take what is left
        output.get_slave().set_ready_probability(1.0);
        wait_for_checks(drain_cycles);
        end_test();
    }

private:
    // how ready the consumer is, and how often the producer leaves a gap of a few cycles before the next operation
    struct phase {
        double ready_probability;
        double gap_probability;
    };

    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 1000;
    static constexpr int max_gap = 4;

    const std::vector<phase> phases = {
        {1.0, 0.0},
        {0.5, 0.0},
        {0.1, 0.0},
        {1.0, 0.5},
        {0.5, 0.5},
        {0.9, 0.1},
        {0.1, 0.9},
    };

    void idle_inputs() {
        a_master.idle(0);
        b_master.idle(0);
        operation_master.idle(0);
    }

    // the three streams are valid together and are held until they are taken, which is when the output is ready.
    // They are idle for a few cycles first when the phase says so
    void send(const fp_add_model::operands &input, const phase &current) {
        if(chance(rng) < current.gap_probability){
            idle_inputs();
            clk.wait_cycles(1 + rng() % max_gap);
        }
        a_master.put(input.a);
        b_master.put(input.b);
        operation_master.put(input.subtract);
        do {
            wait(clk.posedge());
        } while(!input_a.get_bus().ready.read());
        // when the next operation follows right away this is overwritten in the same instant
        idle_inputs();
        input_classes.hit(model.classify(input));
        scoreboard.expect({model.reference(input), input.subtract, 0, false}, (static_cast<uint64_t>(input.a) << 32) | input.b);
    }

    // every rising edge, with the values the edge sees
    void check_protocol() {
        if(!checking) return;
        auto &report = sctb::reporter::instance();
        const auto &out_bus = output.get_bus();
        const bool ready = out_bus.ready.read();

        if(input_a.get_bus().ready.read() != ready || input_b.get_bus().ready.read() != ready ||
           input_operation.get_bus().ready.read() != ready){
            report.error(sctb::format("[protocol] at %s: the ready of the inputs (%d/%d/%d) is not the ready of the output (%d)",
                                      sc_time_stamp().to_string().c_str(), input_a.get_bus().ready.read(),
                                      input_b.get_bus().ready.read(), input_operation.get_bus().ready.read(), ready));
        }

        if(held){
            if(!out_bus.valid.read()){
                report.error(sctb::format("[protocol] at %s: the output dropped its valid before it was accepted", sc_time_stamp().to_string().c_str()));
            } else if(out_bus.data.read() != held_data){
                report.error(sctb::format("[protocol] at %s: the output data changed from %s to %s before it was accepted",
                                          sc_time_stamp().to_string().c_str(), sctb::hex(held_data, 8).c_str(),
                                          sctb::hex(out_bus.data.read(), 8).c_str()));
            }
        }
        held = out_bus.valid.read() && !ready;
        held_data = out_bus.data.read();
    }

    const fp_add_model model{};
    sctb::axis_source<> input_a{*this, "in_a", 32};
    sctb::axis_source<> input_b{*this, "in_b", 32};
    sctb::axis_source<> input_operation{*this, "operation", 1};
    // ready_probability starts at 1, run() sets it for each phase
    sctb::axis_sink<> output{*this, "out", 32, 1.0, 2};
    sctb::axis_master<> &a_master = input_a.get_master();
    sctb::axis_master<> &b_master = input_b.get_master();
    sctb::axis_master<> &operation_master = input_operation.get_master();
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fp_add", model, &fp_add_model::compare};
    sctb::coverpoint input_classes{*this, "input class", model.get_class_names()};
    const int64_t n_vectors = vectors(2000000);
    std::mt19937_64 rng{3};
    std::uniform_real_distribution<double> chance{0.0, 1.0};

    bool checking = false;
    bool held = false;
    uint64_t held_data = 0;
};

SCTB_MAIN(fp_add_protocol_tb)
