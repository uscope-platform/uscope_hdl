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

#ifndef SCTB_AXIL_ENDPOINTS_HPP
#define SCTB_AXIL_ENDPOINTS_HPP

#include <systemc.h>

#include <cstdint>
#include <string>

#include "sctb/axil/bus.hpp"
#include "sctb/axil/connect.hpp"
#include "sctb/axil/master.hpp"
#include "sctb/axil/slave.hpp"
#include "sctb/clocking.hpp"

namespace sctb {

    class bench;

    /// The master end of an AXI4-Lite interface of the device: the bus and a master that drives it, which is all the
    /// plumbing an interface of a device that is a slave needs
    class axil_driver {
    public:
        /// Connected to the device of the bench and added to its waveform
        axil_driver(bench &tb, const std::string &name, uint32_t data_bits = 32, uint32_t addr_bits = 32);

        /// Connects the ports of the model called <name>_awvalid and so on to the bus
        void connect(const sc_module &model) {connect_axil(bus, model, name);}

        const axil_bus &get_bus() const {return bus;}
        axil_bus &get_bus() {return bus;}
        axil_master &get_master() {return master;}

    private:
        // the bench constructor delegates to this one
        axil_driver(const std::string &name, const clock &clk, uint32_t data_bits = 32, uint32_t addr_bits = 32);

        std::string name;
        axil_bus bus;
        axil_master master;
    };

    /// The slave end of an AXI4-Lite interface of the device, for a device that is an AXI-Lite master: the bus and a
    /// slave that answers it
    class axil_responder {
    public:
        /// Connected to the device of the bench and added to its waveform
        axil_responder(bench &tb, const std::string &name, uint32_t data_bits = 32, uint32_t addr_bits = 32);

        /// Connects the ports of the model called <name>_awvalid and so on to the bus
        void connect(const sc_module &model) {connect_axil(bus, model, name);}

        const axil_bus &get_bus() const {return bus;}
        axil_bus &get_bus() {return bus;}
        axil_slave &get_slave() {return slave;}

    private:
        // the bench constructor delegates to this one
        axil_responder(const std::string &name, const clock &clk, uint32_t data_bits = 32, uint32_t addr_bits = 32);

        std::string name;
        axil_bus bus;
        axil_slave slave;
    };

}

#endif //SCTB_AXIL_ENDPOINTS_HPP
