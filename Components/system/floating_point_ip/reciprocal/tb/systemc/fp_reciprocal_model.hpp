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

// Self checking testbench for fp_reciprocal, the reference is the single precision division 1/x of the C++ compiler:

#ifndef FP_RECIPROCAL_MODEL_HPP
#define FP_RECIPROCAL_MODEL_HPP

#include <cstdint>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "sctb/axis.hpp"
#include "sctb/report.hpp"

class fp_reciprocal_model {
public:

    // random words are almost always normal and in the middle of the range, so the corners are generated on purpose
    uint32_t generate(std::mt19937_64 &rng) const {
        const uint32_t value = rng();
        switch(rng() % 10){
            case 0:
                // zero or denormal, with every position of the leading one: the result overflows
                return (value & sign_mask) | ((value & mantissa_mask) >> (rng() % 23));
            case 1:
                // infinity or NaN
                return pack(rng() % 2, 255, (rng() % 2) ? 0 : ((rng() & mantissa_mask) | 1));
            case 2:
                // the top of the range, the result is denormal or the smallest normal numbers
                return pack(rng() % 2, 254 - rng() % 4, rng() & mantissa_mask);
            case 3:
                // the bottom of the range, the result overflows or is the biggest numbers
                return pack(rng() % 2, 1 + rng() % 4, rng() & mantissa_mask);
            case 4:
                // around 1.0
                return pack(rng() % 2, 125 + rng() % 5, rng() & mantissa_mask);
            case 5:
                // the mantissas on the rounding edges
                return pack(rng() % 2, 1 + rng() % 254, edge_mantissa(rng));
            case 6:
                // powers of two, the result is exact
                return pack(rng() % 2, rng() % 255, 0);
            default:
                return pack(value >> 31, 1 + rng() % 254, value & mantissa_mask);
        }
    }

    // The directed vectors, sent before the random ones, in both signs:
    // - the special values
    // - every exponent with the mantissas on the rounding edges
    // - every position of the bit of a denormal
    std::vector<uint32_t> directed() const {
        std::vector<uint32_t> list;
        const auto both_signs = [&list](uint32_t value) {
            list.push_back(value);
            list.push_back(value | sign_mask);
        };
        for(uint32_t value : {0x00000000u, 0x00000001u, 0x007FFFFFu, 0x00800000u, 0x00800001u, 0x3F800000u, 0x3F800001u,
                              0x3F7FFFFFu, 0x40000000u, 0x7F7FFFFFu, 0x7F800000u, 0x7FC00000u, 0x7FA00001u}){
            both_signs(value);
        }
        const std::vector<uint32_t> edge_mantissas = {0, 1, 2, 3, 0x3FFFFF, 0x400000, 0x400001, 0x555555, 0x2AAAAA,
                                                      0x7FFFFD, 0x7FFFFE, 0x7FFFFF};
        for(uint32_t exponent = 0; exponent < 256; exponent++){
            for(uint32_t mantissa : edge_mantissas) both_signs(pack(0, exponent, mantissa));
        }
        for(int bit = 0; bit < 23; bit++){
            for(uint32_t low : {0u, 1u, 3u}) both_signs((1u << bit) | (low & ((1u << bit) - 1)));
        }
        return list;
    }

    uint64_t reference(uint32_t input) const {
        float a;
        std::memcpy(&a, &input, sizeof(a));
        // volatile: the division has to be done by the machine in single precision at run time
        volatile float one = 1.0f;
        const float result_float = one / a;
        uint32_t result;
        std::memcpy(&result, &result_float, sizeof(result));
        return result;
    }

    std::vector<std::string> get_class_names() const {
        return {"nan", "infinity", "zero", "denormal operand", "overflow", "denormal result", "exact", "normal result"};
    }

    size_t classify(uint32_t input) const {
        const uint32_t exponent = (input & exponent_mask) >> 23;
        const uint32_t mantissa = input & mantissa_mask;
        const uint64_t result = reference(input);
        if(exponent == 255) return mantissa ? 0 : 1;
        if(exponent == 0 && mantissa == 0) return 2;
        // only a denormal operand has a reciprocal that overflows
        if(is_infinity(result)) return 4;
        if(exponent == 0) return 3;
        if((result & exponent_mask) == 0) return 5;
        if(mantissa == 0) return 6;
        return 7;
    }

    /// Empty when the result is the expected one, otherwise what is wrong with it
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t input) const {
        if(is_nan(expected.data) ? !is_nan(actual.data) : actual.data != expected.data){
            return sctb::format("wrong result: in = %s, out = %s, expected = %s", sctb::hex(input, 8).c_str(),
                                sctb::hex(actual.data, 8).c_str(), sctb::hex(expected.data, 8).c_str());
        }
        if(!actual.same_sideband(expected)){
            return sctb::format("metadata not carried through: in = %s, dest/user/tlast = %u/%u/%d, expected %u/%u/%d",
                                sctb::hex(input, 8).c_str(), actual.dest, actual.user, actual.tlast,
                                expected.dest, expected.user, expected.tlast);
        }
        return {};
    }

private:
    static constexpr uint32_t sign_mask = 0x80000000;
    static constexpr uint32_t exponent_mask = 0x7F800000;
    static constexpr uint32_t mantissa_mask = 0x007FFFFF;

    static bool is_nan(uint64_t bits) {
        return (bits & exponent_mask) == exponent_mask && (bits & mantissa_mask) != 0;
    }

    static bool is_infinity(uint64_t bits) {
        return (bits & exponent_mask) == exponent_mask && (bits & mantissa_mask) == 0;
    }

    static uint32_t pack(uint32_t sign, uint32_t exponent, uint32_t mantissa) {
        return (sign << 31) | (exponent << 23) | mantissa;
    }

    // all ones, all zeros, or one bit with its neighbours
    static uint32_t edge_mantissa(std::mt19937_64 &rng) {
        if(rng() % 2) return mantissa_mask - rng() % 3;
        return ((1u << (rng() % 23)) + rng() % 3 - 1) & mantissa_mask;
    }
};

#endif //FP_RECIPROCAL_MODEL_HPP
