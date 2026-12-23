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

// Reference model of fp_itf, the conversion of a signed integer to a single precision float:
// - the integer is a signed 32 bit one, or with FP_ITF_Q015 a signed 16 bit fixed point number with 15 fractional bits
// - the result is rounded to the nearest float, a tie goes to the even one
// - zero gives +0.0

#ifndef FP_ITF_MODEL_HPP
#define FP_ITF_MODEL_HPP

#include <cstdint>
#include <cstring>
#include <string>

#include "sctb/axis.hpp"
#include "sctb/report.hpp"

class fp_itf_model {
public:
#ifdef FP_ITF_Q015
    // the number of bits of the input
    static constexpr int input_bits = 16;
#else
    static constexpr int input_bits = 32;
#endif

    uint64_t reference(uint32_t input) const {
#ifdef FP_ITF_Q015
        // 16 bit integers and the division by a power of two are exact in a float
        const float value = static_cast<float>(static_cast<int16_t>(input & 0xFFFF)) / 32768.0f;
#else
        // the rounding mode is never changed, so this is to the nearest even
        const float value = static_cast<float>(static_cast<int32_t>(input));
#endif
        uint32_t bits;
        std::memcpy(&bits, &value, sizeof(bits));
        return bits;
    }

    /// Empty when the result is the expected one, otherwise what is wrong with it
    std::string compare(const sctb::axis_beat<> &expected, const sctb::axis_beat<> &actual, uint64_t input) const {
        if(actual.data != expected.data){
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
};

#endif //FP_ITF_MODEL_HPP
