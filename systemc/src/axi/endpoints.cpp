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

#include "sctb/axi/endpoints.hpp"

#include "sctb/bench.hpp"

namespace sctb {

    axi_driver::axi_driver(const std::string &interface_name, const clock &clk, uint32_t data_bits, uint32_t addr_bits, uint32_t id_bits,
                           uint32_t user_bits) :
        name(interface_name), bus(interface_name, data_bits, addr_bits, id_bits, user_bits), master(bus, clk) {}

    axi_responder::axi_responder(const std::string &interface_name, const clock &clk, uint32_t data_bits, uint32_t addr_bits, uint32_t id_bits,
                                 uint32_t user_bits) :
        name(interface_name), bus(interface_name, data_bits, addr_bits, id_bits, user_bits), slave(interface_name + "_slave", bus, clk) {}

    axi_driver::axi_driver(bench &tb, const std::string &interface_name, uint32_t data_bits, uint32_t addr_bits, uint32_t id_bits, uint32_t user_bits) :
        axi_driver(interface_name, tb.clk, data_bits, addr_bits, id_bits, user_bits) {
        connect(tb.device());
        tb.waveform.add(bus);
    }

    axi_responder::axi_responder(bench &tb, const std::string &interface_name, uint32_t data_bits, uint32_t addr_bits, uint32_t id_bits, uint32_t user_bits) :
        axi_responder(interface_name, tb.clk, data_bits, addr_bits, id_bits, user_bits) {
        connect(tb.device());
        tb.waveform.add(bus);
    }

}
