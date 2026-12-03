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

// Self checking testbench for the model of the floating point multiplier IP that fcore_multiplier_ip becomes under Verilator,
// the reference is the C++ compiler. The two input streams are driven in the same cycle.

#include <cmath>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "Vfcore_multiplier_ip_shim.h"
#include "sctb/testbench.hpp"
#include "fp32.hpp"

/// What the multiplier does: the float product of the two operands, with denormal operands and results flushed to zero
class fcore_multiplier_model {
public:
    void generate(std::mt19937_64 &rng, uint32_t &a, uint32_t &b) const {
        a = fp32::generate(rng);
        b = fp32::generate(rng);
    }

    uint32_t reference(uint32_t a, uint32_t b) const {
        const float x = fp32::to_float(fp32::flush_denormal(a));
        const float y = fp32::to_float(fp32::flush_denormal(b));
        const uint32_t product = fp32::to_bits(x * y);
        if(fp32::is_nan(product)) return product;
        // a result is flushed when it is still below the smallest normal number once rounded to 24 bits with no limit
        // on the exponent: the product of two floats is exact in a double, the scale keeps the rounding away from the denormals
        const auto scaled = static_cast<float>(static_cast<double>(x) * static_cast<double>(y) * 0x1p100);
        return std::fabs(scaled) < 0x1p-26f ? product & fp32::sign_mask : product;
    }

    /// Empty when the result is the expected one, otherwise what is wrong with it. The tag is the operands
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t tag) const {
        const std::string operands = sctb::hex(tag & 0xFFFFFFFF, 8) + " * " + sctb::hex(tag >> 32, 8);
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

    static uint64_t get_tag(uint32_t a, uint32_t b) {return a | (static_cast<uint64_t>(b) << 32);}

    /// Which kind of result the operands give
    size_t classify(uint32_t a, uint32_t b) const {return fp32::binary_class(raw_product(a, b), a, b);}

private:
    // the product, denormal results included
    static uint32_t raw_product(uint32_t a, uint32_t b) {return fp32::to_bits(fp32::to_float(a) * fp32::to_float(b));}
};

/// Reset, a stream of random operations, wait for the pipeline to empty, then the checks of the totals.
/// Every operation is put on the two input streams in the same cycle and the result it must give is said right after,
/// the scoreboard compares it with what comes out
class fcore_multiplier_tb : public sctb::testbench<Vfcore_multiplier_ip_shim> {
public:
    fcore_multiplier_tb(int argc, char *argv[]) : testbench(argc, argv) {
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

            // the sideband of the result is the one of operand a, the IP has no dest and no tlast
            a.put(operand_a, n, n + user_offset, (n & 1) != 0);
            b.put(operand_b);
            clk.wait_cycles(1);

            result_classes.hit(model.classify(operand_a, operand_b));
            scoreboard.expect({model.reference(operand_a, operand_b), n, n + user_offset, (n & 1) != 0}, fcore_multiplier_model::get_tag(operand_a, operand_b));
        }
        progress.finish();
        sctb::check_throughput(n_vectors, sc_time_stamp() - start, clk);

        a.idle();
        b.idle();
        wait_for_checks(latency + drain_cycles);
        sctb::check_latency(scoreboard, latency);
        end_test();
    }

private:
    // two conversions of two cycles and one cycle for the product
    static constexpr int latency = 5;
    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 16;
    static constexpr uint32_t user_offset = 5;

    const fcore_multiplier_model model{};
    // the two streams going in, driven, and the one coming out, answered
    sctb::axis_source<> operand_a{*this, "a", 32};
    sctb::axis_source<> operand_b{*this, "b", 32};
    sctb::axis_sink<> result{*this, "result", 32};
    sctb::axis_master<> &a = operand_a.get_master();
    sctb::axis_master<> &b = operand_b.get_master();
    // the sequence says what each operation must give
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fcore_multiplier_ip", model, &fcore_multiplier_model::compare};
    sctb::coverpoint result_classes{*this, "result class", fp32::binary_class_names()};
    const int64_t n_vectors = vectors(10000000);
    std::mt19937_64 rng{1};
};

SCTB_MAIN(fcore_multiplier_tb)
