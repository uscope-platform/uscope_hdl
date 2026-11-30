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

// Self checking testbench of fCore, the first step towards fuzzing it: one program, written as raw instruction words,
// is loaded through the AXI port of the instruction store, run, and the register file is read back through the debug
// interface and compared with what the program has to leave in it.
//
// The program loads 3.0 in r1 and adds it to itself in r2:
//
//     ldc r1, 3.0
//     nop x6
//     add r1, r1, r2
//     nop x6
//     stop
//
// The core does not stall on a register that is still being written, so the nops after ldc give it the time to write
// r1 before add reads it. done goes high as soon as stop is decoded, possibly before the add is written back, so the
// nops before stop let the add finish before done says the program is over.

#include <cstdint>
#include <string>
#include <vector>

#include "Vfcore_core_shim.h"
#include "sctb/testbench.hpp"

class fcore_core_tb : public sctb::testbench<Vfcore_core_shim> {
public:
    fcore_core_tb(int argc, char *argv[]) : testbench(argc, argv) {
        dut.run(core_run);
        dut.done(core_done);
        dut.fault(core_fault);
        waveform.add("run", core_run);
        waveform.add("done", core_done);
        waveform.add("fault", core_fault);
        stages({"reset", "load", "run", "read_back"});
        timeout = sc_time(1, SC_MS);
    }

    void run() override {
        stage("reset");
        reset_dut(4, 10);

        stage("load");
        for(size_t i = 0; i < program.size(); i++){
            const sctb::axi_response response = master.write(i * 4, program[i]);
            if(response != sctb::axi_response::okay) error(sctb::format("the write of word %zu of the program was answered %s", i, sctb::to_string(response)));
        }
        master.idle(10);

        stage("run");
        core_run.write(true);
        clk.wait_cycles(1);
        core_run.write(false);
        int64_t cycles = 0;
        while(!core_done.read() && cycles < max_run_cycles){
            if(core_fault.read()) {
                error(sctb::format("the core raised fault %lld cycles after run", static_cast<long long>(cycles)));
                break;
            }
            clk.wait_cycles(1);
            cycles++;
        }
        if(!core_done.read()) error(sctb::format("done did not come within %lld cycles of run", static_cast<long long>(max_run_cycles)));
        else sctb::reporter::instance().info(sctb::format("the program took %lld cycles", static_cast<long long>(cycles)));
        master.idle(10);

        stage("read_back");
        for(uint32_t reg = 0; reg < registers; reg++){
            uint64_t value = 0;
            const sctb::axi_response response = master.read(uint64_t(debug_base + reg) * 4, value);
            if(response != sctb::axi_response::okay) error(sctb::format("the read of r%u was answered %s", reg, sctb::to_string(response)));
            const uint32_t expected = expected_value(reg);
            if(value != expected) error(sctb::format("r%u is %s, expected %s", reg, sctb::hex(value, 8).c_str(), sctb::hex(expected, 8).c_str()));
        }
        end_test();
    }

private:
    // the registers of channel 0, and the word address of the debug interface, the one after the instruction store
    static constexpr uint32_t registers = 64;
    static constexpr uint32_t debug_base = 4096;
    static constexpr int64_t max_run_cycles = 200;

    static constexpr uint32_t three = 0x40400000;   // 3.0
    static constexpr uint32_t six = 0x40c00000;     // 6.0

    // What the program has to leave in the registers: r1 and r2, every other one is 0
    static uint32_t expected_value(uint32_t reg) {
        if(reg == 1) return three;
        if(reg == 2) return six;
        return 0;
    }

    void error(const std::string &message) {sctb::reporter::instance().error(message);}

    // The image of the instruction store: a metadata word, which the core counts but does not read (the length of the
    // program and the number of channels, as the assembler writes it), the end of the metadata, an empty io map and an
    // empty common io section, each ended by a separator (0xc), then the program, whose stop is also the separator
    // that ends it. An instruction is the opcode in bits 4:0, then operand a, operand b and the destination, 6 bits each
    const std::vector<uint32_t> program = {
        0x00100001,                         // metadata: 16 words of program, 1 channel
        0x0000000c,                         // end of the metadata
        0x0000000c,                         // empty io map
        0x0000000c,                         // empty common io
        0x00000026, three,                  // ldc r1, 3.0
        0, 0, 0, 0, 0, 0,                   // nop x6
        0x00040821,                         // add r1, r1, r2
        0, 0, 0, 0, 0, 0,                   // nop x6
        0x0000000c                          // stop
    };

    // the AXI port of the instruction store, which also reaches the registers through the debug interface
    sctb::axi_driver programmer{*this, "axi"};
    sctb::axi_master &master = programmer.get_master();
    sc_signal<bool> core_run{"core_run"};
    sc_signal<bool> core_done{"core_done"};
    sc_signal<bool> core_fault{"core_fault"};
};

SCTB_MAIN(fcore_core_tb)
