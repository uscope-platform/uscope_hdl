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

`timescale 10 ns / 1 ns

// sine_core with plain ports, Verilator can not have interface or unpacked array ports on the top level module
module sine_core_shim (
    input wire clock,
    input wire reset,
    input wire trigger,
    input wire [31:0] phase_word,
    input wire [31:0] amplitude,
    input wire [31:0] initial_phase,
    input wire [31:0] dc_offset,
    output wire out_valid,
    output wire [23:0] out_data
);

    wire [31:0] parameters[15:0];
    assign parameters = '{0: dc_offset, 1: amplitude, 2: phase_word, 3:initial_phase, default: 32'd0};

    axi_stream #(.DATA_WIDTH(24)) data_out();
    assign data_out.ready = 1'b1;
    assign out_valid = data_out.valid;
    assign out_data = data_out.data;

    sine_core #(
        .OUTPUT_TYPE("INTERPOLATED")
    )dut (
        .clock(clock),
        .trigger(trigger),
        .parameters(parameters),
        .data_out(data_out)
    );

endmodule
