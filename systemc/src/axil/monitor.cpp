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

#include "sctb/axil/monitor.hpp"

#include "sctb/report.hpp"
#include "sctb/run.hpp"

namespace sctb {

    axil_monitor::axil_monitor(const std::string &monitor_name, axil_bus &axil, const clock &clk) : name(monitor_name), bus(axil) {
        spawn_every_cycle(monitor_name, clk, *this, &axil_monitor::sample);
    }

    void axil_monitor::error(const std::string &message) const {
        reporter::instance().error(format("[%s] %s", name.c_str(), message.c_str()));
    }

    // the values read are the ones from before the clock edge, like the ones the RTL sees
    void axil_monitor::sample() {
        if(bus.awvalid.read() && bus.awready.read()) write_addresses.push_back(bus.awaddr.read());
        if(bus.wvalid.read() && bus.wready.read()) write_data.push_back({bus.wdata.read(), bus.wstrb.read()});
        // the address and the data of a write are put together as soon as both are there
        while(!write_addresses.empty() && !write_data.empty()) {
            axil_write write;
            write.address = write_addresses.front();
            write.data = write_data.front().data;
            write.strobe = write_data.front().strobe;
            write_addresses.pop_front();
            write_data.pop_front();
            awaiting_response.push_back(write);
        }
        if(bus.bvalid.read() && bus.bready.read()) {
            if(awaiting_response.empty()) {
                error("write response (b channel) with no write waiting for one");
            } else {
                axil_write write = awaiting_response.front();
                awaiting_response.pop_front();
                write.response = static_cast<axi_response>(bus.bresp.read() & 3);
                for(auto &listener : write_listeners) listener(write);
            }
        }

        if(bus.arvalid.read() && bus.arready.read()) read_addresses.push_back(bus.araddr.read());
        if(bus.rvalid.read() && bus.rready.read()) {
            if(read_addresses.empty()) {
                error("read data (r channel) with no read waiting for it");
            } else {
                axil_read read;
                read.address = read_addresses.front();
                read_addresses.pop_front();
                read.data = bus.rdata.read();
                read.response = static_cast<axi_response>(bus.rresp.read() & 3);
                for(auto &listener : read_listeners) listener(read);
            }
        }
    }

}
