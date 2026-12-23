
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
// See the License for the specific language governing prmissions and
// limitations under the License.
`timescale 10 ns / 1 ns

module fp_fti #(
    parameter FIXED_POINT_Q015 = 0
) (
    input wire clock,
    input wire enable,
    input wire [31:0] in_a,
    // goes through the pipeline with the operand, and comes out with the result
    input wire [31:0] destination,
    output fcore_types::operation_result result
);

// 9 bits, the exponent of infinities and NaNs is 128
reg signed [8:0] exponent = 0;
reg [23:0] mantissa = 0;
reg subnormal = 0;
reg sign = 0;

reg stage_1_valid = 0;
reg stage_1_sign = 0;

reg [31:0] s1_dest;

////////////////////////////////////////////////////////
//           STAGE 1: EXTRACT FP COMPONENTS           //
////////////////////////////////////////////////////////

always_ff @(posedge clock)begin
    stage_1_valid <= enable;
    s1_dest <= destination;
    if(enable)begin
        mantissa <= {1, in_a[22:0]};
        exponent <=  $signed({1'b0, in_a[30:23]})-9'sd127;
        subnormal <= in_a[30:23] == 0;
        // a NaN gives the smallest integer, like a value out of the range on the negative side
        sign <= in_a[31] | (in_a[30:23] == 8'hFF && in_a[22:0] != 0);
    end
end


////////////////////////////////////////////////////////
//          STAGE 2: SHIFT THE DECIMAL POINT          //
////////////////////////////////////////////////////////

reg stage_2_valid = 0;
reg stage_2_sign = 0;
reg [23:0] stage_2_mantissa = 0;

wire overflow;
// -2^31 is the only value of this size that fits, and saturating gives it too
assign overflow = exponent >= 31;

reg [32-1:0] raw_shifted_data;
reg signed [7:0] lsb_index;


reg [31:0] s2_dest;

always_ff @(posedge clock)begin

    s2_dest <= s1_dest;

    stage_2_valid <= stage_1_valid;
    stage_2_mantissa <= mantissa;
    stage_2_sign <= sign;
    if(subnormal)begin
        raw_shifted_data <= 0;
    end else if(overflow)begin
        raw_shifted_data <= sign ? {1, {(32-1){1'b0}}}:  {(32-1){1'b1}};
    end else begin
        if($signed(exponent)<0) begin
            raw_shifted_data <= 0;
        end else if(exponent<23)begin
            raw_shifted_data <= mantissa>>(23-exponent);
        end else begin
            raw_shifted_data <= mantissa << (exponent-23);
        end
    end

    if (($signed(exponent) < -1) || ($signed(exponent) >= 23)) begin
        lsb_index <= 8'sd0;
    end else begin
        lsb_index <= 23 - exponent;
    end
end

////////////////////////////////////////////////////////
//           STAGE 3: ROUND TO NEAREST EVEN           //
////////////////////////////////////////////////////////



    wire round_up;
    fti_rounding_engine #(
        .DATA_WIDTH(24)
    ) rounder (
        .data_in(stage_2_mantissa),
        .lsb_index(lsb_index),
        .mantissa_lsb(raw_shifted_data[0]),
        .round_up(round_up)
    );



// rounding and negation share one carry chain: -(x + r) = ~x + (1 - r)
always_ff @(posedge clock)begin
    result.value <= (raw_shifted_data ^ {32{stage_2_sign}}) + (stage_2_sign ^ round_up);
    result.valid <= stage_2_valid;
    result.destination <= s2_dest;
end

endmodule
