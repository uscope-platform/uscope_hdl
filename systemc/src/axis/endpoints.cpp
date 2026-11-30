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

#include "sctb/axis/endpoints.hpp"

#include "sctb/bench.hpp"

namespace sctb {

    template <typename data_type, typename dest_type, typename user_type>
    axis_source<data_type, dest_type, user_type>::axis_source(const std::string &stream, const clock &clk, uint32_t data_bits, uint32_t dest_bits,
                                                             uint32_t user_bits) :
        name(stream), bus(stream, data_bits, dest_bits, user_bits), master(bus, clk) {}

    template <typename data_type, typename dest_type, typename user_type>
    axis_source<data_type, dest_type, user_type>::axis_source(bench &tb, const std::string &stream, uint32_t data_bits, uint32_t dest_bits,
                                                             uint32_t user_bits) :
        axis_source(stream, tb.clk, data_bits, dest_bits, user_bits) {
        connect(tb.device());
        tb.waveform.add(bus);
    }

    template <typename data_type, typename dest_type, typename user_type>
    axis_sink<data_type, dest_type, user_type>::axis_sink(const std::string &stream, const clock &clk, uint32_t data_bits, double ready_probability,
                                                          uint64_t seed, uint32_t dest_bits, uint32_t user_bits) :
        name(stream), bus(stream, data_bits, dest_bits, user_bits), slave(stream + "_slave", bus, clk, ready_probability, seed) {}

    template <typename data_type, typename dest_type, typename user_type>
    axis_sink<data_type, dest_type, user_type>::axis_sink(bench &tb, const std::string &stream, uint32_t data_bits, double ready_probability,
                                                          uint64_t seed, uint32_t dest_bits, uint32_t user_bits) :
        axis_sink(stream, tb.clk, data_bits, ready_probability, seed, dest_bits, user_bits) {
        connect(tb.device());
        tb.waveform.add(bus);
    }

    // the beat of the signals of the bus is the one the testbenches use, the specializations of the endpoints with
    // other types would have to be instantiated here as well
    template class axis_source<>;
    template class axis_sink<>;
    // a stream whose data is a word: the beat carries 32 bits, the bus is 64 either way
    template class axis_source<uint32_t, uint32_t, uint32_t>;
    template class axis_sink<uint32_t, uint32_t, uint32_t>;

}
