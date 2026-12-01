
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

module fp_mul (
    input wire clock,
    axi_stream.slave in_a,
    axi_stream.slave in_b,
    axi_stream.master out
);

    // out.ready enables the whole pipeline, when it is low every register holds its value
    // the three inputs are expected to be valid together
    assign in_a.ready = out.ready;
    assign in_b.ready = out.ready;

    wire inputs_valid;
    assign inputs_valid = in_a.valid & in_b.valid;

    /////////////////////////////////////////
    //   stage 0: extract fp components    //
    /////////////////////////////////////////

    reg s0_a_sign = 0;
    reg [7:0] s0_a_exponent = 0;
    reg [23:0] s0_a_mantissa = 0;

    reg s0_b_sign = 0;
    reg [7:0] s0_b_exponent = 0;
    reg [23:0] s0_b_mantissa = 0;

    reg stage_0_valid = 0;

    always_ff @(posedge clock) if(out.ready) begin
        stage_0_valid <= inputs_valid;
        if(inputs_valid)begin
            s0_a_sign <= in_a.data[31];
            s0_a_exponent <= (in_a.data[30:23] == 0) ? 8'd1 : in_a.data[30:23];
            s0_a_mantissa <= {in_a.data[30:23] != 0, in_a.data[22:0]};

            s0_b_sign <=  in_b.data[31];
            s0_b_exponent <= (in_b.data[30:23] == 0) ? 8'd1 : in_b.data[30:23];
            s0_b_mantissa <= {in_b.data[30:23] != 0, in_b.data[22:0]};
        end
    end

    /////////////////////////////////////////
    //       stage 1: add exponents.       //
    /////////////////////////////////////////
    
    reg [23:0] s1_a_mantissa = 0;
    reg [23:0] s1_b_mantissa = 0;

    reg stage_1_valid = 0;

    reg signed [9:0] exponent_sum = 0;
    reg s1_sign = 0;

    always_ff @(posedge clock) if(out.ready) begin

        s1_a_mantissa <= s0_a_mantissa;
        s1_b_mantissa <= s0_b_mantissa;

        stage_1_valid <= stage_0_valid;

        exponent_sum <= 10'(s0_a_exponent + s0_b_exponent) - 127;
        s1_sign <= s0_a_sign ^ s0_b_sign;
    end


    /////////////////////////////////////////
    //         stage 2: mul mantisse       //
    /////////////////////////////////////////

    reg [47:0] s2_mantissa_result = 0;
    reg stage_2_valid = 0;

    reg s2_sign = 0;
    reg signed [9:0] s2_exponent = 0;

    always_ff @(posedge clock) if(out.ready) begin
        stage_2_valid <= stage_1_valid;
        s2_exponent <= exponent_sum;
        s2_sign <= s1_sign;
        s2_mantissa_result <= s1_a_mantissa * s1_b_mantissa;
    end


    /////////////////////////////////////////
    //     stage 3: normalize result       //
    /////////////////////////////////////////


    reg s3_sign = 0;
    reg stage_3_valid = 0;
    reg signed [9:0] s3_exponent = 0;
    reg [46:0] s3_mantissa = 0;
    reg s3_sticky = 0;

    always_ff @(posedge clock) if(out.ready) begin
        s3_sign <= s2_sign;
        stage_3_valid <= stage_2_valid;
        if(s2_mantissa_result[47]) begin
            s3_exponent <= s2_exponent + 1;
            s3_mantissa <= s2_mantissa_result[47:1];
            s3_sticky <= s2_mantissa_result[0];
        end else begin
            s3_exponent <= s2_exponent;
            s3_mantissa <= s2_mantissa_result[46:0];
            s3_sticky <= 0;
        end
    end

    /////////////////////////////////////////
    //           stage 4: round            //
    /////////////////////////////////////////
    

    wire guard = s3_mantissa[22];
    wire sticky = s3_sticky | |s3_mantissa[21:0];

    wire round_up;
    assign round_up = guard & (sticky | s3_mantissa[23]); 
        

        wire [24:0] rounded_mantissa;
        assign rounded_mantissa = {1'b0, s3_mantissa[46:23]} + {24'b0, round_up};

        wire carry;
        wire signed [9:0] rounded_exponent;
        assign carry = rounded_mantissa[24];
        assign rounded_exponent = s3_exponent + $signed({9'b0, carry});

    always_ff @(posedge clock) if(out.ready) begin
        out.valid <= stage_3_valid;
        out.data <= {s3_sign,rounded_exponent[7:0], rounded_mantissa[22:0]};
    end
    
endmodule
