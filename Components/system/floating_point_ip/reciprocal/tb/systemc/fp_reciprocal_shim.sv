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

// fp_reciprocal with the ports of the streams the SystemC testbench drives and samples, so that the testbench does
// not depend on the ports of fp_reciprocal
module fp_reciprocal_shim (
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

    // fp_reciprocal has no handshake: it takes an operand when enable is high and never holds back its input. The user
    // of the input is the destination that comes out with the result. reset and out_ready are not used
    assign in_ready = 1'b1;

    fp_reciprocal #(
        .FLUSH_DENORMALS(0)
    )dut (
        .clock(clock),
        .enable(in_valid),
        .in_a(in_data),
        .destination(in_user),
        .result(result)
    );

    assign out_valid = result.valid;
    assign out_data = result.value;
    assign out_dest = result.destination;
    assign out_user = 32'b0;
    assign out_tlast = 1'b0;

endmodule
