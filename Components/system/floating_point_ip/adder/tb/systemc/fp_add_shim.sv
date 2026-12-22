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

// fp_add with plain ports instead of axi_stream interfaces: Verilator can not
// have interface ports on the top level module, so this is what the SystemC testbench is connected to.
// The ports have the width of the streams, the testbench adapts to them.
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

    axi_stream #(.DATA_WIDTH(32)) in_a();
    axi_stream #(.DATA_WIDTH(32)) in_b();
    axi_stream #(.DATA_WIDTH(1)) operation();
    axi_stream #(.DATA_WIDTH(32)) out();

    assign in_a.valid = in_a_valid;
    assign in_a.data = in_a_data;
    assign in_a.dest = in_a_dest;
    assign in_a.user = in_a_user;
    assign in_a.tlast = in_a_tlast;
    assign in_a_ready = in_a.ready;

    assign in_b.valid = in_b_valid;
    assign in_b.data = in_b_data;
    assign in_b.dest = in_b_dest;
    assign in_b.user = in_b_user;
    assign in_b.tlast = in_b_tlast;
    assign in_b_ready = in_b.ready;

    assign operation.valid = operation_valid;
    assign operation.data = operation_data;
    assign operation.dest = operation_dest;
    assign operation.user = operation_user;
    assign operation.tlast = operation_tlast;
    assign operation_ready = operation.ready;

    assign out_valid = out.valid;
    assign out_data = out.data;
    assign out_dest = out.dest;
    assign out_user = out.user;
    assign out_tlast = out.tlast;
    assign out.ready = out_ready;

    fp_add dut (
        .clock(clock),
        .enable(1),
        .in_a(in_a),
        .in_b(in_b),
        .operation(operation.data),
        .out(out)
    );

endmodule
