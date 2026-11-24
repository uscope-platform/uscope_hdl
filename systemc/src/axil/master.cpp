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

#include "sctb/axil/master.hpp"

#include "sctb/report.hpp"

namespace sctb {

    namespace {

        uint64_t mask_of(uint32_t bits) {return bits >= 64 ? ~uint64_t(0) : (uint64_t(1) << bits) - 1;}

    }

    axil_master::axil_master(axil_bus &axil, const clock &clock_source) : bus(axil), clk(clock_source) {drive_idle();}

    bool axil_master::check_address(const char *what, uint64_t address) const {
        if((address & ~mask_of(bus.get_addr_bits())) != 0) {
            reporter::instance().error(format("[%s] the address %s of a %s does not fit the %u bits of the interface", bus.get_name().c_str(),
                                              hex(address, 16).c_str(), what, bus.get_addr_bits()));
            return false;
        }
        return true;
    }

    axi_response axil_master::write(uint64_t address, uint64_t data, uint64_t strobe) {
        if(!check_address("write", address)) return axi_response::slverr;
        if((data & ~mask_of(bus.get_data_bits())) != 0) {
            reporter::instance().error(format("[%s] the data %s does not fit the %u bits of the interface", bus.get_name().c_str(),
                                              hex(data, 16).c_str(), bus.get_data_bits()));
            return axi_response::slverr;
        }

        // the address and the data go out together, the device can take them in either order
        bus.awaddr.write(address);
        bus.awprot.write(transaction_prot);
        bus.awvalid.write(true);
        bus.wdata.write(data);
        bus.wstrb.write(static_cast<uint32_t>(strobe & mask_of(bus.get_data_bits() / 8)));
        bus.wvalid.write(true);

        bool address_pending = true;
        bool data_pending = true;
        while(address_pending || data_pending){
            wait(clk.posedge());
            // the values read are the ones from before the clock edge, like the ones the RTL sees
            if(address_pending && bus.awready.read()) {
                address_pending = false;
                bus.awvalid.write(false);
            }
            if(data_pending && bus.wready.read()) {
                data_pending = false;
                bus.wvalid.write(false);
            }
        }

        // the response comes after the address and the data, ready is raised for it
        bus.bready.write(true);
        do {
            wait(clk.posedge());
        } while(!bus.bvalid.read());
        const auto response = static_cast<axi_response>(bus.bresp.read() & 3);
        bus.bready.write(false);
        return response;
    }

    axi_response axil_master::read(uint64_t address, uint64_t &data) {
        data = 0;
        if(!check_address("read", address)) return axi_response::slverr;

        bus.araddr.write(address);
        bus.arprot.write(transaction_prot);
        bus.arvalid.write(true);
        // the data can come as soon as the address is taken, and nothing else is waited for
        bus.rready.write(true);

        bool address_pending = true;
        while(true){
            wait(clk.posedge());
            if(address_pending && bus.arready.read()) {
                address_pending = false;
                bus.arvalid.write(false);
            }
            if(bus.rvalid.read()) break;
        }
        // a device that answers in the cycle its address is taken has taken it too
        if(address_pending) bus.arvalid.write(false);
        data = bus.rdata.read();
        const auto response = static_cast<axi_response>(bus.rresp.read() & 3);
        bus.rready.write(false);
        return response;
    }

    void axil_master::idle(int64_t cycles) {clk.wait_cycles(cycles);}

    void axil_master::drive_idle() {
        bus.awvalid.write(false);
        bus.wvalid.write(false);
        bus.bready.write(false);
        bus.arvalid.write(false);
        bus.rready.write(false);
        bus.awaddr.write(0);
        bus.araddr.write(0);
        bus.wdata.write(0);
        bus.wstrb.write(0);
        bus.awprot.write(0);
        bus.arprot.write(0);
    }

}
