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

// Self checking testbench for the model of the floating point IP that converts an integer to a float that fcore_itf_ip becomes under Verilator,
// the reference is the C++ compiler.

#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "Vfcore_itf_ip_shim.h"
#include "sctb/testbench.hpp"
#include "fp32.hpp"

/// What the integer to float conversion does: the signed 32 bit integer as a float, rounded to nearest even
class fcore_itf_model {
public:
    // random words are almost never small, and almost never a tie of the rounding, so those are generated on purpose
    uint32_t generate(std::mt19937_64 &rng) const {
        const uint32_t value = rng();
        switch(rng() % 7){
            case 0:
                // a small integer, which is exact
                return static_cast<uint32_t>(static_cast<int32_t>(rng() % 2001) - 1000);
            case 1:
                // around 2^24, where the float can not hold every integer any more
                return static_cast<uint32_t>(((rng() % 2) ? 1 : -1) * (static_cast<int32_t>(1u << 24) + static_cast<int32_t>(rng() % 64) - 32));
            case 2:
                // the ends of the range
                return (rng() % 2) ? 0x80000000u + static_cast<uint32_t>(rng() % 8) : 0x7FFFFFFFu - static_cast<uint32_t>(rng() % 8);
            case 3:
                return 0;
            case 4: {
                // exactly half way between two floats, with either sign
                const uint32_t extra = 1 + rng() % 7;
                const uint32_t magnitude = (((1u << 23) | (static_cast<uint32_t>(rng()) & 0x7FFFFF)) << extra) | (1u << (extra - 1));
                return (rng() % 2) ? magnitude : -magnitude;
            }
            default:
                return value;
        }
    }

    uint32_t reference(uint32_t operand) const {return fp32::to_bits(static_cast<float>(static_cast<int32_t>(operand)));}

    /// Empty when the result is the expected one, otherwise what is wrong with it. The tag is the operand
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t tag) const {
        if(actual.data != expected.data){
            return sctb::format("wrong result: in = %s, out = %s, expected = %s", sctb::hex(tag, 8).c_str(),
                                sctb::hex(actual.data, 8).c_str(), sctb::hex(expected.data, 8).c_str());
        }
        if(!actual.same_sideband(expected)){
            return sctb::format("sideband is not the one of the operand: in = %s, dest/user/tlast = %u/%u/%d, expected %u/%u/%d",
                                sctb::hex(tag, 8).c_str(), actual.dest, actual.user, actual.tlast,
                                expected.dest, expected.user, expected.tlast);
        }
        return {};
    }

    static std::vector<std::string> get_class_names() {return {"zero", "exact", "rounded", "tie", "minimum"};}

    /// Which kind of conversion the operand gives
    size_t classify(uint32_t operand) const {
        if(operand == 0) return 0;
        if(operand == 0x80000000u) return 4;
        const int32_t value = static_cast<int32_t>(operand);
        const uint32_t magnitude = value < 0 ? -operand : operand;
        const int used_bits = 32 - __builtin_clz(magnitude);
        if(used_bits <= 24) return 1;
        const int extra = used_bits - 24;
        const uint32_t discarded = magnitude & ((1u << extra) - 1);
        if(discarded == 0) return 1;
        if(discarded == (1u << (extra - 1))) return 3;
        return 2;
    }
};

/// Reset, a stream of random operations, wait for the pipeline to empty, then the checks of the totals.
/// Every operation is put on the input stream and the result it must give is said right after, the scoreboard compares
/// it with what comes out
class fcore_itf_tb : public sctb::testbench<Vfcore_itf_ip_shim> {
public:
    fcore_itf_tb(int argc, char *argv[]) : testbench(argc, argv) {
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
            const uint32_t operand = model.generate(rng);

            // the sideband of the result is the one of the operand, the IP has no dest and no tlast
            a.put(operand, n, n + user_offset, (n & 1) != 0);
            clk.wait_cycles(1);

            result_classes.hit(model.classify(operand));
            scoreboard.expect({model.reference(operand), n, n + user_offset, (n & 1) != 0}, operand);
        }
        progress.finish();
        sctb::check_throughput(n_vectors, sc_time_stamp() - start, clk);

        a.idle();
        wait_for_checks(latency + drain_cycles);
        sctb::check_latency(scoreboard, latency);
        end_test();
    }

private:
    // one cycle for the conversion to double and two for the narrowing
    static constexpr int latency = 3;
    static constexpr int reset_cycles = 4;
    static constexpr int drain_cycles = 16;
    static constexpr uint32_t user_offset = 5;

    const fcore_itf_model model{};
    // the stream going in, driven, and the one coming out, answered
    sctb::axis_source<> operand_a{*this, "a", 32};
    sctb::axis_sink<> result{*this, "result", 32};
    sctb::axis_master<> &a = operand_a.get_master();
    // the sequence says what each operation must give
    sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fcore_itf_ip", model, &fcore_itf_model::compare};
    sctb::coverpoint result_classes{*this, "result class", model.get_class_names()};
    const int64_t n_vectors = vectors(10000000);
    std::mt19937_64 rng{1};
};

SCTB_MAIN(fcore_itf_tb)
