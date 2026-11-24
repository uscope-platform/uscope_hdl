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

#ifndef SCTB_AXIL_MASTER_HPP
#define SCTB_AXIL_MASTER_HPP

#include <systemc.h>

#include <cstdint>

#include "sctb/axil/bus.hpp"
#include "sctb/clocking.hpp"

namespace sctb {

    /// Drives an AXI4-Lite interface. The calls block until the transaction is over, so they can be made from a thread
    /// like the tasks of axi_lite_BFM are called from an initial block. They return the response of the device.
    ///
    /// One transaction is in flight at a time per direction. The channels of a write and the ones of a read are
    /// independent, so a thread can write while another one reads, to run both at once
    class axil_master {
    public:
        axil_master(axil_bus &bus, const clock &clk);

        /// The strobe says which bytes of the data are written, all of them by default
        axi_response write(uint64_t address, uint64_t data, uint64_t strobe = ~uint64_t(0));
        axi_response read(uint64_t address, uint64_t &data);

        /// The protection bits that the next transactions carry, 0 by default
        void set_prot(uint32_t prot) {transaction_prot = prot & 7;}

        /// Waits for a number of cycles without touching the bus, so it does not disturb a transaction of the other direction
        void idle(int64_t cycles = 1);

    private:
        bool check_address(const char *what, uint64_t address) const;
        void drive_idle();

        axil_bus &bus;
        const clock &clk;
        uint32_t transaction_prot = 0;
    };

}

#endif //SCTB_AXIL_MASTER_HPP
