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


// The reference model of fp_mul and its stimuli.
// The reference is the single precision multiplication of the C++ compiler. A NaN only has to be a NaN, its payload is not checked

#ifndef FP_MUL_MODEL_HPP
#define FP_MUL_MODEL_HPP

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "sctb/axis.hpp"
#include "sctb/report.hpp"

class fp_mul_model {
public:

    struct operands {
        uint32_t a;
        uint32_t b;
    };

    // The exponent of the result is the sum of the two exponents minus the bias, two exponents picked at random
    // almost always overflow or underflow. The second operand is picked from the first one, so that the result lands
    // where the cases of the multiplier are: around 1.0, at the top of the range, at the bottom of the range where it
    // becomes a denormal, with the mantissas on the rounding edges, denormal operands and the special values
    operands generate(std::mt19937_64 &rng) const {
        uint32_t a = normal(rng);
        uint32_t b = normal(rng);
        const int exponent_a = (a & exponent_mask) >> 23;
        switch(rng() % 10){
            case 0:
                break;
            case 1:
            case 2:
                // the result is around 1.0
                b = pack(b >> 31, partner_exponent(exponent_a, 127 + static_cast<int>(rng() % 7) - 3), b & mantissa_mask);
                break;
            case 3:
                // the result is at the top of the range, it rounds up to infinity or it overflows
                b = pack(b >> 31, partner_exponent(exponent_a, max_exponent - 2 + static_cast<int>(rng() % 5)), b & mantissa_mask);
                break;
            case 4:
                // the result is at the bottom of the range, normal, denormal or zero
                b = pack(b >> 31, partner_exponent(exponent_a, static_cast<int>(rng() % 30) - 26), b & mantissa_mask);
                break;
            case 5:
                // zero or denormal
                b = denormal(rng);
                if(rng() % 2) a = denormal(rng);
                break;
            case 6:
                // the mantissas on the rounding edges, the result is around 1.0
                a = pack(a >> 31, exponent_a, edge_mantissa(rng));
                b = pack(b >> 31, partner_exponent(exponent_a, 127 + static_cast<int>(rng() % 3) - 1), edge_mantissa(rng));
                break;
            case 7:
                // infinity or NaN, alone or with another one
                a = special(rng);
                if(rng() % 2) b = special(rng);
                break;
            case 8:
                // a denormal brought back in the normal range by a big operand
                a = denormal(rng);
                b = pack(b >> 31, 150 + rng() % 105, b & mantissa_mask);
                break;
            default:
                // the mantissas on the rounding edges, the result is at the bottom or the top of the range
                a = pack(a >> 31, exponent_a, edge_mantissa(rng));
                b = pack(b >> 31, partner_exponent(exponent_a, (rng() % 2) ? max_exponent - static_cast<int>(rng() % 2) : static_cast<int>(rng() % 4) - 2), edge_mantissa(rng));
                break;
        }
        if(rng() % 2) std::swap(a, b);
        return {a, b};
    }

    // The directed vectors, sent before the random ones. They list the corners instead of hoping the random
    // generator reaches them, and every one is in the four combinations of the signs:
    // - the special values against each other
    // - mantissas on the rounding edges, with the exponents chosen to put the result at every position around the
    //   bottom of the range (normal, denormal, zero) and the top (the biggest number and the overflow)
    // - the exact ties: (1 + 2^-i) * (1 + 2^-j) is a tie when i + j is 24
    // - a single bit denormal against a normal number, for every position of the bit
    std::vector<operands> directed() const {
        std::vector<operands> list;
        const auto all_signs = [&list](uint32_t a, uint32_t b) {
            for(uint32_t sign_a = 0; sign_a < 2; sign_a++){
                for(uint32_t sign_b = 0; sign_b < 2; sign_b++){
                    list.push_back({a | (sign_a << 31), b | (sign_b << 31)});
                }
            }
        };

        const std::vector<uint32_t> special_values = {
            0x00000000, 0x00000001, 0x007FFFFF, 0x00800000, 0x00800001, 0x33800000, 0x3F800000, 0x3FC00000,
            0x40400000, 0x7F7FFFFF, 0x7F800000, 0x7FC00000, 0x7FA00001
        };
        for(uint32_t a : special_values){
            for(uint32_t b : special_values) all_signs(a, b);
        }

        const std::vector<uint32_t> edge_mantissas = {0, 1, 2, 0x3FFFFF, 0x400000, 0x400001, 0x7FFFFE, 0x7FFFFF};
        const std::vector<int> edge_exponents = {0, 1, 2, 64, 127, 128, 200, 253, 254};
        for(int exponent_a : edge_exponents){
            for(int result_exponent = -27; result_exponent <= 3; result_exponent++){
                add_edges(all_signs, exponent_a, result_exponent, edge_mantissas);
            }
            for(int result_exponent = 252; result_exponent <= 256; result_exponent++){
                add_edges(all_signs, exponent_a, result_exponent, edge_mantissas);
            }
            for(int result_exponent = 126; result_exponent <= 128; result_exponent++){
                add_edges(all_signs, exponent_a, result_exponent, edge_mantissas);
            }
        }

        for(int i = 1; i <= 23; i++){
            for(int j = 1; j <= 23; j++){
                for(int exponent : {127, 128, 1, 254}){
                    all_signs(pack(0, exponent, 1u << (23 - i)), pack(0, 127, 1u << (23 - j)));
                }
            }
        }

        for(int bit = 0; bit < 23; bit++){
            for(int exponent_b = 127; exponent_b <= 254; exponent_b++){
                for(uint32_t mantissa_b : {0u, 0x400000u, 0x7FFFFFu}){
                    all_signs(pack(0, 0, 1u << bit), pack(0, exponent_b, mantissa_b));
                }
            }
        }
        return list;
    }

    // what fp_mul does with FLUSH_DENORMALS, set by the build of the test of that configuration
#ifdef FP_MUL_KEEP_DENORMALS
    static constexpr bool flush_denormals = false;
#else
    static constexpr bool flush_denormals = true;
#endif

    // round to nearest even, denormals included. When they are flushed, a denormal operand is a zero, and so is a result
    // that is still below the smallest normal number when it is rounded to 24 bits with no limit on the exponent
    uint64_t reference(const operands &input) const {
        const float a = to_float(flush_denormals ? flushed(input.a) : input.a);
        const float b = to_float(flush_denormals ? flushed(input.b) : input.b);
        const float product = a * b;
        uint32_t result;
        std::memcpy(&result, &product, sizeof(result));
        if(flush_denormals && !is_nan(result)){
            // the product of two floats is exact in a double, the scale keeps the rounding away from the denormals
            const auto scaled = static_cast<float>(static_cast<double>(a) * static_cast<double>(b) * 0x1p100);
            if(std::fabs(scaled) < 0x1p-26f) return result & sign_mask;
        }
        return result;
    }

    std::vector<std::string> get_class_names() const {
        return {"nan result", "infinity operand", "zero operand", "denormal operand", "overflow", "denormal or zero result", "normal result"};
    }

    size_t classify(const operands &input) const {
        const uint64_t result = reference(input);
        const int exponent_a = (input.a & exponent_mask) >> 23;
        const int exponent_b = (input.b & exponent_mask) >> 23;
        if(is_nan(result)) return 0;
        if(exponent_a == 255 || exponent_b == 255) return 1;
        if((input.a & ~sign_mask) == 0 || (input.b & ~sign_mask) == 0) return 2;
        if(exponent_a == 0 || exponent_b == 0) return 3;
        if(is_infinity(result)) return 4;
        if((result & exponent_mask) == 0) return 5;
        return 6;
    }

    /// Empty when the result is the expected one, otherwise what is wrong with it. The tag is the two operands
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t tag) const {
        if(is_nan(expected.data) ? !is_nan(actual.data) : actual.data != expected.data){
            return sctb::format("wrong result: a = %s, b = %s, out = %s, expected = %s", sctb::hex(tag >> 32, 8).c_str(),
                                sctb::hex(tag & 0xFFFFFFFF, 8).c_str(), sctb::hex(actual.data, 8).c_str(),
                                sctb::hex(expected.data, 8).c_str());
        }
        return {};
    }

private:
    static constexpr uint32_t sign_mask = 0x80000000;
    static constexpr uint32_t exponent_mask = 0x7F800000;
    static constexpr uint32_t mantissa_mask = 0x007FFFFF;
    // the biggest exponent of a normal number
    static constexpr int max_exponent = 254;

    static float to_float(uint32_t bits) {
        float value;
        std::memcpy(&value, &bits, sizeof(value));
        return value;
    }

    // a denormal is a zero with its sign
    static uint32_t flushed(uint32_t bits) {return (bits & exponent_mask) == 0 ? bits & sign_mask : bits;}

    static bool is_nan(uint64_t bits) {
        return (bits & exponent_mask) == exponent_mask && (bits & mantissa_mask) != 0;
    }

    static bool is_infinity(uint64_t bits) {
        return (bits & exponent_mask) == exponent_mask && (bits & mantissa_mask) == 0;
    }

    // the exponent of the second operand that gives the wanted exponent of the result, the bias is counted twice
    static int partner_exponent(int exponent, int result_exponent) {
        return std::clamp(result_exponent + 127 - exponent, 1, max_exponent);
    }

    // every pair of mantissas on the edges, with the second exponent that puts the result at the wanted exponent
    template<typename sign_function>
    static void add_edges(const sign_function &all_signs, int exponent_a, int result_exponent, const std::vector<uint32_t> &edge_mantissas) {
        const int exponent_b = result_exponent + 127 - exponent_a;
        if(exponent_b < 0 || exponent_b > max_exponent) return;
        for(uint32_t mantissa_a : edge_mantissas){
            for(uint32_t mantissa_b : edge_mantissas){
                all_signs(pack(0, exponent_a, mantissa_a), pack(0, exponent_b, mantissa_b));
            }
        }
    }

    // an infinity or a NaN, quiet or signaling
    static uint32_t special(std::mt19937_64 &rng) {
        const uint32_t mantissa = (rng() % 2) ? 0 : ((rng() & mantissa_mask) | 1);
        return pack(rng() % 2, 255, mantissa);
    }

    static uint32_t pack(uint32_t sign, uint32_t exponent, uint32_t mantissa) {
        return (sign << 31) | (exponent << 23) | mantissa;
    }

    static uint32_t normal(std::mt19937_64 &rng) {
        return pack(rng() % 2, 1 + rng() % max_exponent, rng() & mantissa_mask);
    }

    // all ones, or one bit with its neighbours: the products that sit on the edge of a round up
    static uint32_t edge_mantissa(std::mt19937_64 &rng) {
        if(rng() % 2) return mantissa_mask - rng() % 3;
        return ((1u << (rng() % 23)) + rng() % 3 - 1) & mantissa_mask;
    }

    // zero, or a denormal with every position of the leading one
    static uint32_t denormal(std::mt19937_64 &rng) {
        const uint32_t mantissa = (rng() % 4 == 0) ? 0 : (rng() & mantissa_mask) >> (rng() % 23);
        return pack(rng() % 2, 0, mantissa);
    }
};

#endif //FP_MUL_MODEL_HPP
