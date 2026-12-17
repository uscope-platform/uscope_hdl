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

// Stimulus only, run with --trace=waveform_generator.fst and look at the waveforms.
// Channel 0 is a sine (dest 0), channel 1 a square wave (dest 1), channel 2 a triangle (dest 2).
// The shim has a trace for each: sine_wave, square_wave and triangle_wave

#include "Vwaveform_generator_shim.h"
#include "sctb/testbench.hpp"

class waveform_generator_tb : public sctb::testbench<Vwaveform_generator_shim> {
public:
    waveform_generator_tb(int argc, char *argv[]) : testbench(argc, argv) {
        dut.trigger(trigger);
        dut.active(active);
        dut.out_valid(out_valid);
        dut.out_data(out_data);
        dut.out_dest(out_dest);
        dut.out_user(out_user);
        dut.out_tlast(out_tlast);
    }

    void run() override {
        reset_dut(4, 10);

        // sine: dc offset, amplitude (32768 is 1.0), phase word, phase
        configure(0, sine, {0, 32768, 256, 0});
        // (a t_delay of 0 leaves the square counter past the period, so it is 1)
        // square: v_on, v_off, t_delay, t_on and period in clock cycles, dest, user
        configure(1, square, {10000, static_cast<uint32_t>(-10000), 1, 5000, 25600, 1, 0});

        // triangle: dc offset, period, start value, increment per trigger, dest, user
        configure(2, triangle, {static_cast<uint32_t>(-50), 32700, 0, 50, 2, 0});

        generate_samples(1024);

        configure(1, square, {10000, static_cast<uint32_t>(-10000), 1, 6400, 25600, 1, 0});

        generate_samples(1024);

        sctb::finish();
    }

private:
    // register addresses, in the order of the struct in waveform_generator.sv
    static constexpr uint32_t enable_address = 0x0;
    static constexpr uint32_t shape_address = 0x4;
    static constexpr uint32_t selector_address = 0x8;
    static constexpr uint32_t parameters_address = 0xC;

    static constexpr uint32_t square = 0, sine = 1, triangle = 2;
    static constexpr uint32_t n_channels = 3;
    // 1 MHz trigger from the 100 MHz bench clock
    static constexpr int trigger_period = 100;

    void configure(uint32_t channel, uint32_t shape, const std::vector<uint32_t> &values) {
        sctb::axil_master &master = axil.get_master();
        master.write(selector_address, channel);
        master.write(shape_address, shape);
        for (size_t i = 0; i < values.size(); i++) master.write(parameters_address + 4 * i, values[i]);
        // writing the number of active channels latches the parameters of the selected one
        master.write(enable_address, n_channels);
    }

    void generate_samples(int samples) {
        for (int sample = 0; sample < samples; sample++) {
            trigger.write(true);
            clk.wait_cycles(1);
            trigger.write(false);
            clk.wait_cycles(trigger_period - 1);
        }
    }

    sctb::axil_driver axil{*this, "axi_in"};
    sc_signal<bool> trigger, active, out_valid, out_tlast;
    sc_signal<uint32_t> out_data, out_dest, out_user;
};

SCTB_MAIN(waveform_generator_tb)
