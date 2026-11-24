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

#include "sctb/axil/bus.hpp"

#include "sctb/report.hpp"

namespace sctb {

    axil_bus::axil_bus(const std::string &name, uint32_t data_width, uint32_t addr_width) :
        awaddr((name + "_awaddr").c_str()),
        awprot((name + "_awprot").c_str()),
        awvalid((name + "_awvalid").c_str()),
        awready((name + "_awready").c_str()),
        wdata((name + "_wdata").c_str()),
        wstrb((name + "_wstrb").c_str()),
        wvalid((name + "_wvalid").c_str()),
        wready((name + "_wready").c_str()),
        bresp((name + "_bresp").c_str()),
        bvalid((name + "_bvalid").c_str()),
        bready((name + "_bready").c_str()),
        araddr((name + "_araddr").c_str()),
        arprot((name + "_arprot").c_str()),
        arvalid((name + "_arvalid").c_str()),
        arready((name + "_arready").c_str()),
        rdata((name + "_rdata").c_str()),
        rresp((name + "_rresp").c_str()),
        rvalid((name + "_rvalid").c_str()),
        rready((name + "_rready").c_str()),
        name(name),
        data_bits(data_width),
        addr_bits(addr_width) {
        // the specification has the data of AXI4-Lite 32 or 64 bits wide
        if(data_width != 32 && data_width != 64) {
            SC_REPORT_FATAL("sctb", format("the data of the bus %s is %u bits wide, it has to be 32 or 64", name.c_str(), data_width).c_str());
        }
        if(addr_width < 1 || addr_width > 64) {
            SC_REPORT_FATAL("sctb", format("the address of the bus %s is %u bits wide, it has to be from 1 to 64", name.c_str(), addr_width).c_str());
        }
    }

}
