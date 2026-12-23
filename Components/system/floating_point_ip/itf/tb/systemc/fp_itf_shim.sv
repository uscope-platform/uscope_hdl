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

// fp_itf with the ports of the streams the SystemC testbench drives and samples, so that the testbench does not
// depend on the ports of fp_itf. The input is the low INPUT_WIDTH bits of in_data, the rest is ignored.
// The user of the input is the destination that comes out with the result. out_ready is not used
module fp_itf_shim #(
    parameter INPUT_WIDTH = 32,
    parameter FIXED_POINT_Q015 = 0
) (
    input wire clock,
    input wire reset,
    input wire in_valid,
    output wire in_ready,
    input wire [31:0] in_data,
    input wire [31:0] in_dest,
    input wire [31:0] in_user,
    input wire in_tlast,
    output wire out_valid,
    input wire out_ready,
    output wire [31:0] out_data,
    output wire [31:0] out_dest,
    output wire [31:0] out_user,
    output wire out_tlast
);

    fcore_types::operation_result result;

    // fp_itf has no handshake: it takes an operand when enable is high and never holds back its input
    assign in_ready = 1'b1;

    // the reset of fp_itf is active low, like the one of the testbench
    fcore_itf #(
        .INPUT_WIDTH(INPUT_WIDTH),
        .FIXED_POINT_Q015(FIXED_POINT_Q015)
    ) dut (
        .clock(clock),
        .reset(reset),
        .enable(in_valid),
        .in_a(in_data[INPUT_WIDTH-1:0]),
        .destination(in_user),
        .result(result)
    );

    assign out_valid = result.valid;
    assign out_data = result.value;
    assign out_dest = result.destination;
    assign out_user = 32'b0;
    assign out_tlast = 1'b0;

endmodule
