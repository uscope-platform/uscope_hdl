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


// The reference model of fp_add and its stimuli, shared by the SystemC testbenches.
// The reference is the single precision addition of the C++ compiler. A NaN only has to be a NaN, its payload is not checked

#ifndef FP_ADD_MODEL_HPP
#define FP_ADD_MODEL_HPP

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#include "sctb/axis.hpp"
#include "sctb/report.hpp"

class fp_add_model {
public:

    struct operands {
        uint32_t a;
        uint32_t b;
        bool subtract;
    };

    // the exponents are the ones around which the cases of the adder are: equal exponents and a cancellation,
    // a difference that puts the smaller operand in the guard, round and sticky bits, denormals, and the bottom
    // of the range where a cancellation gives a denormal
    operands generate(std::mt19937_64 &rng) const {
        uint32_t a = normal(rng);
        uint32_t b = normal(rng);
        const int exponent_a = (a & exponent_mask) >> 23;
        switch(rng() % 10){
            case 0:
                break;
            case 1:
            case 2:
                // exponents that are close, up to equal
                b = pack(b >> 31, clamp_exponent(exponent_a + static_cast<int>(rng() % 7) - 3), b & mantissa_mask);
                break;
            case 3:
                // the same number, with the sign flipped or not and the last bit changed or not: a cancellation to zero or a doubling
                b = a ^ ((rng() % 2) << 31) ^ (rng() % 2);
                break;
            case 4:
                // the smaller operand is far away, it only makes the sticky bit
                b = pack(b >> 31, clamp_exponent(exponent_a - 24 - static_cast<int>(rng() % 100)), b & mantissa_mask);
                break;
            case 5:
                // zero or denormal
                b = denormal(rng);
                if(rng() % 2) a = denormal(rng);
                break;
            case 6:
                // the bottom of the range
                a = pack(a >> 31, 1 + rng() % 3, a & mantissa_mask);
                b = pack(b >> 31, 1 + rng() % 3, b & mantissa_mask);
                break;
            case 7:
                // the smaller operand lands on the guard, round and sticky bits
                b = pack(b >> 31, clamp_exponent(exponent_a - 22 - static_cast<int>(rng() % 6)), b & mantissa_mask);
                break;
            case 8:
                // infinity or NaN, alone or with another one
                a = special(rng);
                if(rng() % 2) b = special(rng);
                break;
            default:
                // the top of the range: the sum overflows, or rounds up to infinity from the biggest number
                a = pack(a >> 31, max_exponent - rng() % 2, (rng() % 2) ? mantissa_mask : (a & mantissa_mask));
                b = pack(b >> 31, max_exponent - rng() % 2, (rng() % 2) ? mantissa_mask : (b & mantissa_mask));
                break;
        }
        if(rng() % 2) std::swap(a, b);
        return {a, b, rng() % 2 != 0};
    }

    // The directed vectors, sent before the random ones. They list the corners instead of hoping the random
    // generator reaches them, and every one is in the four combinations of the sign of a and the operation:
    // - the special values against each other
    // - a, with the mantissas on the rounding edges, against b at every exponent distance from 0 to 28 on both sides:
    //   guard, round and sticky, exact ties, the carry of the sum, the overflow, the denormals and the bottom of the range
    // - b a single bit set at every position: the edge of the sticky bit
    // - b a with its low bits changed, for every number of bits: a cancellation of every depth
    std::vector<operands> directed() const {
        std::vector<operands> list;
        const auto all_signs = [&list](uint32_t a, uint32_t b) {
            for(uint32_t sign_a = 0; sign_a < 2; sign_a++){
                for(uint32_t subtract = 0; subtract < 2; subtract++){
                    list.push_back({a | (sign_a << 31), b, subtract != 0});
                }
            }
        };

        const std::vector<uint32_t> special_values = {
            0x00000000, 0x00000001, 0x007FFFFF, 0x00800000, 0x00800001, 0x33800000, 0x3F800000, 0x3FC00000,
            0x40400000, 0x7F7FFFFF, 0x7F800000, 0x7FC00000, 0x7FA00001, 0x80000000
        };
        for(uint32_t a : special_values){
            for(uint32_t b : special_values) all_signs(a, b);
        }

        const std::vector<uint32_t> edge_mantissas = {0, 1, 2, 0x3FFFFF, 0x400000, 0x400001, 0x7FFFFE, 0x7FFFFF};
        const std::vector<int> edge_exponents = {0, 1, 2, 127, 253, 254};
        for(int exponent_a : edge_exponents){
            for(uint32_t mantissa_a : edge_mantissas){
                for(uint32_t mantissa_b : edge_mantissas){
                    for(int distance = 0; distance <= 28; distance++){
                        for(int exponent_b : {exponent_a - distance, exponent_a + distance}){
                            if(exponent_b < 0 || exponent_b > max_exponent) continue;
                            all_signs(pack(0, exponent_a, mantissa_a), pack(0, exponent_b, mantissa_b));
                        }
                    }
                }
            }
        }

        for(uint32_t mantissa_a : {0x000000u, 0x400000u, 0x7FFFFFu}){
            for(int distance = 0; distance <= 30; distance++){
                all_signs(pack(0, 127, mantissa_a), pack(0, 127 - distance, 0));
                for(int bit = 0; bit < 23; bit++){
                    all_signs(pack(0, 127, mantissa_a), pack(0, 127 - distance, 1u << bit));
                }
            }
        }

        std::mt19937 rng(7);
        for(int i = 0; i < 64; i++){
            const uint32_t mantissa = rng() & mantissa_mask;
            const uint32_t exponent = 1 + rng() % max_exponent;
            for(int bits = 0; bits <= 23; bits++){
                const uint32_t low_bits = (1u << bits) - 1;
                all_signs(pack(0, exponent, mantissa), pack(0, exponent, mantissa ^ low_bits));
                all_signs(pack(0, exponent, mantissa), pack(0, exponent, mantissa ^ (low_bits >> 1 << 1)));
                all_signs(pack(0, exponent, mantissa), pack(0, exponent - 1, (mantissa ^ low_bits) | 0x400000));
            }
        }
        return list;
    }

    // round to nearest even, denormals included
    uint64_t reference(const operands &input) const {
        float a, b;
        std::memcpy(&a, &input.a, sizeof(a));
        std::memcpy(&b, &input.b, sizeof(b));
        const float sum = input.subtract ? a - b : a + b;
        uint32_t result;
        std::memcpy(&result, &sum, sizeof(result));
        return result;
    }

    std::vector<std::string> get_class_names() const {
        return {"nan operand", "infinity operand", "overflow", "zero operand", "denormal operand", "subtract, exponents close", "subtract, exponents far", "add, exponents close", "add, exponents far"};
    }

    size_t classify(const operands &input) const {
        const int exponent_a = (input.a & exponent_mask) >> 23;
        const int exponent_b = (input.b & exponent_mask) >> 23;
        if(is_nan(input.a) || is_nan(input.b)) return 0;
        if(exponent_a == 255 || exponent_b == 255) return 1;
        if(is_infinity(reference(input))) return 2;
        if((input.a & ~sign_mask) == 0 || (input.b & ~sign_mask) == 0) return 3;
        if(exponent_a == 0 || exponent_b == 0) return 4;
        const bool subtraction = ((input.a ^ input.b) >> 31) != input.subtract;
        const bool close = std::abs(exponent_a - exponent_b) <= 1;
        if(subtraction) return close ? 5 : 6;
        return close ? 7 : 8;
    }

    /// Empty when the result is the expected one, otherwise what is wrong with it. The tag is the two operands,
    /// the operation is in the dest of the expected beat
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t tag) const {
        if(is_nan(expected.data) ? !is_nan(actual.data) : actual.data != expected.data){
            return sctb::format("wrong result: a = %s, b = %s, %s, out = %s, expected = %s", sctb::hex(tag >> 32, 8).c_str(),
                                sctb::hex(tag & 0xFFFFFFFF, 8).c_str(), expected.dest ? "subtract" : "add",
                                sctb::hex(actual.data, 8).c_str(), sctb::hex(expected.data, 8).c_str());
        }
        return {};
    }

private:
    static constexpr uint32_t sign_mask = 0x80000000;
    static constexpr uint32_t exponent_mask = 0x7F800000;
    static constexpr uint32_t mantissa_mask = 0x007FFFFF;
    // the biggest exponent of a normal number
    static constexpr int max_exponent = 254;

    static bool is_nan(uint64_t bits) {
        return (bits & exponent_mask) == exponent_mask && (bits & mantissa_mask) != 0;
    }

    static bool is_infinity(uint64_t bits) {
        return (bits & exponent_mask) == exponent_mask && (bits & mantissa_mask) == 0;
    }

    // an infinity or a NaN, quiet or signaling
    static uint32_t special(std::mt19937_64 &rng) {
        const uint32_t mantissa = (rng() % 2) ? 0 : ((rng() & mantissa_mask) | 1);
        return pack(rng() % 2, 255, mantissa);
    }

    static uint32_t pack(uint32_t sign, uint32_t exponent, uint32_t mantissa) {
        return (sign << 31) | (exponent << 23) | mantissa;
    }

    static int clamp_exponent(int exponent) {
        return std::clamp(exponent, 1, max_exponent);
    }

    static uint32_t normal(std::mt19937_64 &rng) {
        return pack(rng() % 2, 1 + rng() % max_exponent, rng() & mantissa_mask);
    }

    // zero, or a denormal with every position of the leading one
    static uint32_t denormal(std::mt19937_64 &rng) {
        const uint32_t mantissa = (rng() % 4 == 0) ? 0 : (rng() & mantissa_mask) >> (rng() % 23);
        return pack(rng() % 2, 0, mantissa);
    }
};

#endif //FP_ADD_MODEL_HPP
