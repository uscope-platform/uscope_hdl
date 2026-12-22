
// Copyright 2024 Filippo Savi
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
`include "helpers.svh"


module fp_itf #(
    parameter FIXED_POINT_Q015 = 0,
    parameter INPUT_WIDTH = 16,
    parameter FORWARD_USER = "FALSE"
) (
    input wire clock,
    input wire reset,
    input wire enable,
    axi_stream.slave in,
    axi_stream.master out
);

    localparam PIPELINE_DEPTH = 3;

    // delay tlast and dest to match pipeline latency

    reg [PIPELINE_DEPTH-1:0] tlast_del = 0;

    always_ff @(posedge clock) begin
        tlast_del <= {tlast_del[PIPELINE_DEPTH-2:0], in.tlast};
    end
    assign out.tlast = tlast_del[PIPELINE_DEPTH-1];


    reg [$bits(in.dest)-1:0] dest_reg [PIPELINE_DEPTH-1:0] = '{default:0};
    reg [$bits(in.user)-1:0] user_reg [PIPELINE_DEPTH-1:0] = '{default:0};


    assign out.dest = dest_reg[PIPELINE_DEPTH-1];
    assign out.user = FORWARD_USER == "TRUE"? user_reg[PIPELINE_DEPTH-1] : get_axis_metadata(32, 1, 1);

    generate
        always_ff@(posedge clock)begin
            dest_reg[0] <= in.dest;
            user_reg[0] <= in.user;
            for(integer i = 1; i < PIPELINE_DEPTH; i++) begin
                dest_reg[i] <= dest_reg[i-1];
                user_reg[i] <= user_reg[i-1];
            end
        end
    endgenerate


    assign in.ready = out.ready;

    // the value is normalized to the width of the datapath, a bit more than the mantissa and the rounding bits
    localparam NORMALIZED_WIDTH = INPUT_WIDTH > 26 ? INPUT_WIDTH : 26;

    axi_stream #(.DATA_WIDTH(INPUT_WIDTH+1), .USER_WIDTH(1)) stage_1(); // sign is mapped to user field;
    axi_stream #(.DATA_WIDTH(NORMALIZED_WIDTH), .USER_WIDTH(1)) stage_2(); // sign is mapped to user field, the exponent to the dest field;

    // -----------------------
    // Stage 1: Sign + Abs
    // -----------------------

    always_ff @(posedge clock) begin
        if (!reset) begin
            stage_1.valid <= 0;
        end else begin
            stage_1.valid <= in.valid & enable;
            stage_1.user  <= in.data[INPUT_WIDTH-1];

            if(in.data[INPUT_WIDTH-1])begin
                stage_1.data <= (~in.data + 1'b1);
            end else begin
                stage_1.data <= in.data;
            end
        end
    end



    function  logic [$clog2(INPUT_WIDTH)-1:0] get_msb_index (input logic [31:0] value);

        integer i;
        logic [$clog2(INPUT_WIDTH)-1:0] msb = 0;
        for (i = 0; i < INPUT_WIDTH; i++)
            if (value[i]) msb = i;
        get_msb_index = msb;
    endfunction

    // -----------------------
    // Stage 2: Normalization + Exponent
    // -----------------------

    // the leading one is shifted to the top, so that the rounding looks at fixed bits instead of at bits that depend on
    // the position of the leading one
    wire [$clog2(INPUT_WIDTH)-1:0] msb_index = get_msb_index(stage_1.data);
    wire [NORMALIZED_WIDTH-1:0] normalized = NORMALIZED_WIDTH'(stage_1.data) << (NORMALIZED_WIDTH - 1 - msb_index);

    always_ff @(posedge clock) begin
        if (!reset) begin
            stage_2.valid <= 0;
        end else begin
            stage_2.valid <= stage_1.valid;
            stage_2.user  <= stage_1.user;
            stage_2.data  <= normalized;
            if(FIXED_POINT_Q015)begin
                stage_2.dest <= 127 + (msb_index - 15);
            end else begin
                stage_2.dest <= 127 + msb_index;
            end
        end
    end

    // -----------------------
    // Stage 3: Rounding + Pack
    // -----------------------

    // the mantissa and the rounding bits are the bits right under the leading one
    wire [22:0] mantissa = stage_2.data[NORMALIZED_WIDTH-2 -: 23];
    wire guard = stage_2.data[NORMALIZED_WIDTH-25];
    wire sticky = |stage_2.data[NORMALIZED_WIDTH-26:0];

    wire round_up = guard & (sticky | mantissa[0]);

    // a mantissa that rounds up to 2.0 carries into the exponent when they are incremented together
    wire [30:0] rounded = {stage_2.dest[7:0], mantissa} + 31'(round_up);

    always_ff @(posedge clock) begin
        if (!reset) begin
            out.valid <= 0;
        end else begin
            out.valid <= stage_2.valid;

            if (!stage_2.data[NORMALIZED_WIDTH-1]) begin
                out.data <= 32'h0000_0000; // zero
            end else begin
                out.data <= {stage_2.user, rounded};
            end
        end
    end

endmodule
