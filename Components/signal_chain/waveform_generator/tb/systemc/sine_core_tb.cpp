// Copyright 2026 Filippo Savi
// Author: Filippo Savi <filssavi@gmail.com>
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Stimulus only, run with --trace=sine.fst and look at the waveforms

#include "Vsine_core_shim.h"
#include "sctb/testbench.hpp"

class sine_core_tb : public sctb::testbench<Vsine_core_shim> {
public:
    sine_core_tb(int argc, char *argv[]) : testbench(argc, argv) {
        dut.trigger(trigger);
        dut.phase_word(phase_word);
        dut.amplitude(amplitude);
        dut.dc_offset(dc_offset);
        dut.initial_phase(initial_phase);
        dut.out_valid(out_valid);
        dut.out_data(out_data);
    }

    void run() override {
        reset_dut();
        amplitude.write(800000); // gain of 1.0
        dc_offset.write(10000);
        initial_phase.write(8192*2);

        // four periods of a 16 bit angle advancing by the word on every trigger
        for (uint32_t word : {64u, 256u, 1024u}) {
            phase_word.write(word);
            for (uint32_t sample = 0; sample < 4 * 65536 / word; sample++) {
                trigger.write(true);
                clk.wait_cycles(1);
                trigger.write(false);
                clk.wait_cycles(trigger_period - 1);
            }
        }

        sctb::finish();
    }

private:
    // 1 MHz trigger from the 100 MHz bench clock
    static constexpr int trigger_period = 100;

    sc_signal<bool> trigger, out_valid;
    sc_signal<uint32_t> phase_word, amplitude, dc_offset,initial_phase, out_data;
};

SCTB_MAIN(sine_core_tb)
