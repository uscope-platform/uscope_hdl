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

// Reference model of fp_fti, the conversion of a single precision float to a signed 32 bit integer.
// It does what the Xilinx floating point IP it replaces does (bit accurate C model, floating point operator v7.1):
// - the value is rounded to the nearest integer, a tie goes to the even one
// - a value out of the range, infinities included, saturates to the biggest or the smallest integer
// - a NaN gives the smallest integer

#ifndef FP_FTI_MODEL_HPP
#define FP_FTI_MODEL_HPP

#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>

#include "sctb/axis.hpp"
#include "sctb/report.hpp"

class fp_fti_model {
public:

    uint64_t reference(uint32_t input) const {
        float value;
        std::memcpy(&value, &input, sizeof(value));
        if(std::isnan(value)) return int_min;
        if(value >= 2147483648.0f) return int_max;
        if(value < -2147483648.0f) return int_min;
        // the rounding mode is never changed, so this is to the nearest even
        return static_cast<uint32_t>(static_cast<int32_t>(std::nearbyint(value)));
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

private:
    static constexpr uint32_t int_max = 0x7FFFFFFF;
    static constexpr uint32_t int_min = 0x80000000;
};

#endif //FP_FTI_MODEL_HPP
