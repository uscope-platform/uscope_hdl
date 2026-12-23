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

// fp_add with the ports of the streams the SystemC testbench drives and samples, so that the testbench does not
// depend on the ports of fp_add. out_ready is not used, fp_add does not hold its output.
// fp_add has no reset, the port is only there because the testbench connects it
module fp_add_shim (
    input wire clock,
    input wire reset,
    input wire in_a_valid,
    output wire in_a_ready,
    input wire [31:0] in_a_data,
    input wire [31:0] in_a_dest,
    input wire [31:0] in_a_user,
    input wire in_a_tlast,
    input wire in_b_valid,
    output wire in_b_ready,
    input wire [31:0] in_b_data,
    input wire [31:0] in_b_dest,
    input wire [31:0] in_b_user,
    input wire in_b_tlast,
    input wire operation_valid,
    output wire operation_ready,
    input wire operation_data,
    input wire [31:0] operation_dest,
    input wire [31:0] operation_user,
    input wire operation_tlast,
    output wire out_valid,
    input wire out_ready,
    output wire [31:0] out_data,
    output wire [31:0] out_dest,
    output wire [31:0] out_user,
    output wire out_tlast
);

    fcore_types::operation_result result;

    // fp_add has no handshake, it takes an operation when enable is high and never holds back its inputs. The three
    // streams the testbench drives are valid together, and the user of the first one is the destination that comes
    // out with the result
    assign in_a_ready = 1'b1;
    assign in_b_ready = 1'b1;
    assign operation_ready = 1'b1;

    fp_add dut (
        .clock(clock),
        .enable(in_a_valid & in_b_valid & operation_valid),
        .operation(operation_data),
        .in_a(in_a_data),
        .in_b(in_b_data),
        .destination(in_a_user),
        .result(result)
    );

    assign out_valid = result.valid;
    assign out_data = result.value;
    assign out_dest = result.destination;
    assign out_user = 32'b0;
    assign out_tlast = 1'b0;

endmodule
