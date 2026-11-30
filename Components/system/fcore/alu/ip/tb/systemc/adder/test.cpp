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

// Self checking testbench for the model of the floating point adder IP that fcore_adder_ip becomes under Verilator,
// the reference is the float addition of the C++ compiler. The three input streams are driven in the same cycle.

#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "Vfcore_adder_ip_shim.h"
#include "sctb/testbench.hpp"
#include "fp32.hpp"

/// What the adder does: the float sum of the two operands, with a denormal result flushed to zero. A subtraction is
/// the addition of the second operand with its sign flipped, so the model only has additions: "added" is the second
/// operand as it is added
class fcore_adder_model {
public:
    void generate(std::mt19937_64 &rng, uint32_t &a, uint32_t &b) const {
        a = fp32::generate(rng);
        if(rng() % 4 == 0){
            // close to the opposite of a, which cancels most of the bits or all of them
            b = (a ^ fp32::sign_mask) ^ (static_cast<uint32_t>(rng()) & (0xFFFFFFFFu >> (rng() % 32)));
        } else {
            b = fp32::generate(rng);
        }
    }

    uint32_t reference(uint32_t a, uint32_t added) const {return fp32::flush_denormal(raw_sum(a, added));}

    /// Empty when the result is the expected one, otherwise what is wrong with it. The tag is the operands
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t tag) const {
        const std::string operands = sctb::hex(tag & 0xFFFFFFFF, 8) + " + " + sctb::hex(tag >> 32, 8);
        if(!fp32::matches(actual.data, expected.data)){
            return sctb::format("wrong result: %s, out = %s, expected = %s", operands.c_str(),
                                sctb::hex(actual.data, 8).c_str(), sctb::hex(expected.data, 8).c_str());
        }
        if(!actual.same_sideband(expected)){
            return sctb::format("sideband is not the one of operand a: %s, dest/user/tlast = %u/%u/%d, expected %u/%u/%d",
                                operands.c_str(), actual.dest, actual.user, actual.tlast,
                                expected.dest, expected.user, expected.tlast);
        }
        return {};
    }

    static uint64_t get_tag(uint32_t a, uint32_t added) {return a | (static_cast<uint64_t>(added) << 32);}

    /// Which kind of result the operands give
    size_t classify(uint32_t a, uint32_t added) const {return fp32::binary_class(raw_sum(a, added), a, added);}

    static std::vector<std::string> get_operation_names() {return {"add", "subtract"};}

private:
    // the sum before a denormal is flushed
    static uint32_t raw_sum(uint32_t a, uint32_t added) {return fp32::to_bits(fp32::to_float(a) + fp32::to_float(added));}
};

/// Reset, a stream of random operations, wait for the pipeline to empty, then the checks of the totals.
/// Every operation is put on the three input streams in the same cycle and the result it must give is said right
/// after, the scoreboard compares it with what comes out
class fcore_adder_tb : public sctb::testbench<Vfcore_adder_ip_shim> {
public:
    fcore_adder_tb(int argc, char *argv[]) : testbench(argc, argv) {
        // the sink hands what comes out to the scoreboard
        scoreboard.watch(result);
    }

    void run() override {
        reset_dut(reset_cycles);

        sctb::progress progress(n_vectors);
        const sc_time start = sc_time_stamp();
        for(int64_t i = 0; i < n_vectors; i++){
            progress.update(i);
            const auto n = static_cast<uint32_t>(i);
            uint32_t operand_a;
            uint32_t operand_b;
            model.generate(rng, operand_a, operand_b);
            const bool subtract = (rng() & 1) != 0;
            const uint32_t added = subtract ? operand_b ^ fp32::sign_mask : operand_b;

            // the sideband of the result is the one of operand a, the IP has no dest and no tlast
            a.put(operand_a, n, n + user_offset, (n & 1) != 0);
            b.put(operand_b);
            op.put(subtract ? 1 : 0);
            clk.wait_cycles(1);

            operations.hit(subtract ? 1 : 0);
            result_classes.hit(model.classify(operand_a, added));
            scoreboard.expect({model.reference(operand_a, added), 0, n + user_offset, false}, fcore_adder_model::get_tag(operand_a, added));
        }
        progress.finish();
        sctb::check_throughput(n_vectors, sc_time_stamp() - start, clk);

        a.idle();
        b.idle();
        op.idle();
        wait_for_checks(latency + drain_cycles);
        sctb::check_latency(scoreboard, latency);
        end_test();
    }

private:
    // two conversions of two cycles and one cycle for the sum
    static constexpr int latency = 5;
    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 16;
    static constexpr uint32_t user_offset = 5;

    const fcore_adder_model model;
    // the three streams going in, driven, and the one coming out, answered
    sctb::axis_source<> operand_a{*this, "a", 32};
    sctb::axis_source<> operand_b{*this, "b", 32};
    sctb::axis_source<> operation{*this, "op", 32};
    sctb::axis_sink<> result{*this, "result", 32};
    sctb::axis_master<> &a = operand_a.get_master();
    sctb::axis_master<> &b = operand_b.get_master();
    sctb::axis_master<> &op = operation.get_master();
    // the sequence says what each operation must give
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fcore_adder_ip", model, &fcore_adder_model::compare};
    sctb::coverpoint result_classes{*this, "result class", fp32::binary_class_names()};
    sctb::coverpoint operations{*this, "operation", model.get_operation_names()};
    const int64_t n_vectors = vectors(10000000);
    std::mt19937_64 rng{1};
};

SCTB_MAIN(fcore_adder_tb)
