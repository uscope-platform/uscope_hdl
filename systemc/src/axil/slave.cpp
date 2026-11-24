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

#include "sctb/axil/slave.hpp"

#include "sctb/run.hpp"

namespace sctb {

    namespace {

        uint64_t byte_mask(uint32_t strobe, uint32_t bytes) {
            uint64_t mask = 0;
            for(uint32_t byte = 0; byte < bytes; byte++){
                if(strobe & (1u << byte)) mask |= uint64_t(0xff) << (8 * byte);
            }
            return mask;
        }

    }

    axil_slave::axil_slave(const std::string &name, axil_bus &axil, const clock &clk) : bus(axil), bytes(axil.get_data_bits() / 8) {
        bus.awready.write(false);
        bus.wready.write(false);
        bus.bvalid.write(false);
        bus.arready.write(false);
        bus.rvalid.write(false);
        spawn_every_cycle(name, clk, *this, &axil_slave::step);
    }

    uint64_t axil_slave::peek(uint64_t address) const {
        const auto found = memory.find(address & ~uint64_t(bytes - 1));
        return found == memory.end() ? 0 : found->second;
    }

    void axil_slave::poke(uint64_t address, uint64_t data) {memory[address & ~uint64_t(bytes - 1)] = data;}

    void axil_slave::step() {
        step_write();
        step_read();
    }

    // the values read are the ones from before the clock edge, like the ones the RTL sees, and what is written is seen at the next one
    void axil_slave::step_write() {
        if(bus.awvalid.read() && bus.awready.read()) {
            current_write.address = bus.awaddr.read();
            have_address = true;
        }
        if(bus.wvalid.read() && bus.wready.read()) {
            current_write.data = bus.wdata.read();
            current_write.strobe = bus.wstrb.read();
            have_data = true;
        }
        if(responding) {
            if(bus.bvalid.read() && bus.bready.read()) {
                responding = false;
                have_address = false;
                have_data = false;
            } else if(write_wait > 0) {
                write_wait--;
            }
        } else if(have_address && have_data) {
            write_answer = answer;
            if(write_answer == axi_response::okay) {
                const uint64_t mask = byte_mask(current_write.strobe, bytes);
                poke(current_write.address, (peek(current_write.address) & ~mask) | (current_write.data & mask));
            }
            current_write.response = write_answer;
            for(auto &listener : write_listeners) listener(current_write);
            write_wait = latency;
            responding = true;
        }
        bus.awready.write(!have_address && !responding && !is_hung);
        bus.wready.write(!have_data && !responding && !is_hung);
        bus.bvalid.write(responding && write_wait == 0 && !is_hung);
        bus.bresp.write(static_cast<uint32_t>(write_answer));
    }

    void axil_slave::step_read() {
        if(!reading) {
            if(bus.arvalid.read() && bus.arready.read()) {
                current_read = axil_read();
                current_read.address = bus.araddr.read();
                read_answer = answer;
                current_read.response = answer;
                read_wait = latency;
                reading = true;
                for(auto &listener : read_listeners) listener(current_read);
            }
        } else if(bus.rvalid.read() && bus.rready.read()) {
            reading = false;
        } else if(read_wait > 0) {
            read_wait--;
        }
        bus.arready.write(!reading && !is_hung);
        bus.rvalid.write(reading && read_wait == 0 && !is_hung);
        bus.rresp.write(static_cast<uint32_t>(read_answer));
        bus.rdata.write(reading && read_answer == axi_response::okay ? peek(current_read.address) : 0);
    }

}
