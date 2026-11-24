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

#ifndef SCTB_AXIL_BUS_HPP
#define SCTB_AXIL_BUS_HPP

#include <systemc.h>

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#include "sctb/axi/bus.hpp"

namespace sctb {

    /// The signals of an AXI4-Lite interface, the five channels: the write address (aw), the write data (w), the write
    /// response (b), the read address (ar) and the read data (r). Counterpart of the axi_lite interface in Common. It
    /// has no ids, bursts or last: every transaction is one beat of the full width of the bus.
    /// The response is the same as the one of axi_bus, axi_response. The address and the data are 64 bits wide in the
    /// signals and the widths of the interface are how many of those bits are used. The ports of the model can be
    /// narrower than the signals, connect_axil adapts them
    class axil_bus {
    public:
        explicit axil_bus(const std::string &name, uint32_t data_bits = 32, uint32_t addr_bits = 32);

        const std::string &get_name() const {return name;}
        uint32_t get_data_bits() const {return data_bits;}
        uint32_t get_addr_bits() const {return addr_bits;}

        /// Keeps a port view alive as long as the bus, see axi_bus::adopt_port_view
        void adopt_port_view(std::shared_ptr<void> view) {port_views.push_back(std::move(view));}

        // write address
        sc_signal<uint64_t> awaddr;
        sc_signal<uint32_t> awprot;
        sc_signal<bool> awvalid;
        sc_signal<bool> awready;
        // write data
        sc_signal<uint64_t> wdata;
        sc_signal<uint32_t> wstrb;
        sc_signal<bool> wvalid;
        sc_signal<bool> wready;
        // write response
        sc_signal<uint32_t> bresp;
        sc_signal<bool> bvalid;
        sc_signal<bool> bready;
        // read address
        sc_signal<uint64_t> araddr;
        sc_signal<uint32_t> arprot;
        sc_signal<bool> arvalid;
        sc_signal<bool> arready;
        // read data
        sc_signal<uint64_t> rdata;
        sc_signal<uint32_t> rresp;
        sc_signal<bool> rvalid;
        sc_signal<bool> rready;

    private:
        std::string name;
        uint32_t data_bits;
        uint32_t addr_bits;
        std::vector<std::shared_ptr<void>> port_views;
    };

}

#endif //SCTB_AXIL_BUS_HPP
