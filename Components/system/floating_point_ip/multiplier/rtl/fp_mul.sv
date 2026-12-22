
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

module fp_mul #(
    string FORWARD_USER = "A",
    string FORWARD_DEST = "A",
    string FORWARD_TLAST = "A",
    // denormal inputs are treated as zero and results below the smallest normal number are flushed to a zero with their
    // sign, instead of being handled: the normalization is a shift of at most one bit
    parameter integer FLUSH_DENORMALS = 1
)  (
    input wire clock,
    input wire enable,
    axi_stream.slave in_a,
    axi_stream.slave in_b,
    axi_stream.master out
);
    localparam dest_width = FORWARD_DEST == "A" ?  in_a.DEST_WIDTH : in_b.DEST_WIDTH;
    localparam user_width = FORWARD_USER == "A" ?  in_a.USER_WIDTH : in_b.USER_WIDTH;

    // out.ready enables the whole pipeline, when it is low every register holds its value
    // the two inputs are expected to be valid together
    assign in_a.ready = out.ready;
    assign in_b.ready = out.ready;

    wire inputs_valid;
    assign inputs_valid = in_a.valid & in_b.valid & enable;

    /////////////////////////////////////////
    //   stage 0: extract fp components    //
    /////////////////////////////////////////

    reg s0_a_sign = 0;
    // the exponent field is all ones, infinities and NaNs
    reg s0_a_exponent_max = 0;
    reg [7:0] s0_a_exponent = 0;
    reg [23:0] s0_a_mantissa = 0;

    reg s0_b_sign = 0;
    reg s0_b_exponent_max = 0;
    reg [7:0] s0_b_exponent = 0;
    reg [23:0] s0_b_mantissa = 0;

    reg stage_0_valid = 0;

    reg [user_width-1:0] s0_user;
    reg [dest_width-1:0] s0_dest;
    reg s0_tlast;

    always_ff @(posedge clock) if(out.ready) begin
        stage_0_valid <= inputs_valid;
        if(inputs_valid)begin
                
            if(FORWARD_USER == "A")
                s0_user <= in_a.user;
            else if(FORWARD_USER == "B")
                s0_user <= in_b.user;

            if(FORWARD_DEST == "A")
                s0_dest <= in_a.dest;
            else if(FORWARD_DEST == "B")
                s0_dest <= in_b.dest;

            if(FORWARD_TLAST == "A")
                s0_tlast <= in_a.tlast;
            else if(FORWARD_TLAST == "B")
                s0_tlast <= in_b.tlast;

            s0_a_sign <= in_a.data[31];
            s0_a_exponent_max <= in_a.data[30:23] == 8'hFF;
            s0_a_exponent <= (in_a.data[30:23] == 0) ? 8'd1 : in_a.data[30:23];
            s0_a_mantissa <= {in_a.data[30:23] != 0, in_a.data[22:0]};

            s0_b_sign <=  in_b.data[31];
            s0_b_exponent_max <= in_b.data[30:23] == 8'hFF;
            s0_b_exponent <= (in_b.data[30:23] == 0) ? 8'd1 : in_b.data[30:23];
            s0_b_mantissa <= {in_b.data[30:23] != 0, in_b.data[22:0]};
        end
    end

    /////////////////////////////////////////
    //       stage 1: add exponents.       //
    /////////////////////////////////////////

    // zeros, infinities and NaNs skip the datapath, the result is decided here and carried to the output.
    // It is decided on the registers of stage 0: the inputs of the module arrive too late to also be decoded.
    // The hidden bit of a mantissa is 0 when the exponent field is, for zeros and denormals
    wire product_sign;
    assign product_sign = s0_a_sign ^ s0_b_sign;

    wire a_is_nan, a_is_infinity, a_is_zero, b_is_nan, b_is_infinity, b_is_zero;
    assign a_is_nan = s0_a_exponent_max && (s0_a_mantissa[22:0] != 0);
    assign a_is_infinity = s0_a_exponent_max && (s0_a_mantissa[22:0] == 0);
    assign a_is_zero = !s0_a_mantissa[23] && (FLUSH_DENORMALS || s0_a_mantissa[22:0] == 0);
    assign b_is_nan = s0_b_exponent_max && (s0_b_mantissa[22:0] != 0);
    assign b_is_infinity = s0_b_exponent_max && (s0_b_mantissa[22:0] == 0);
    assign b_is_zero = !s0_b_mantissa[23] && (FLUSH_DENORMALS || s0_b_mantissa[22:0] == 0);

    // an infinity times zero is a NaN
    wire infinity_times_zero;
    assign infinity_times_zero = (a_is_infinity & b_is_zero) | (a_is_zero & b_is_infinity);

    reg [31:0] special_result;
    always_comb begin
        special_result = {product_sign, 8'hFF, 23'b0};
        if(a_is_zero | b_is_zero)begin
            special_result = {product_sign, 31'b0};
        end
        if(a_is_nan | b_is_nan | infinity_times_zero)begin
            special_result = 32'h7FC00000;
        end
    end

    reg [23:0] s1_a_mantissa = 0;
    reg [23:0] s1_b_mantissa = 0;

    reg stage_1_valid = 0;
    reg s1_special = 0;
    reg [31:0] s1_special_result = 0;

    reg signed [9:0] exponent_sum = 0;
    reg s1_sign = 0;

    reg [user_width-1:0] s1_user;
    reg [dest_width-1:0] s1_dest;
    reg s1_tlast;

    always_ff @(posedge clock) if(out.ready) begin

        s1_a_mantissa <= s0_a_mantissa;
        s1_b_mantissa <= s0_b_mantissa;

        stage_1_valid <= stage_0_valid;
        s1_special <= s0_a_exponent_max | s0_b_exponent_max | a_is_zero | b_is_zero;
        s1_special_result <= special_result;

        exponent_sum <= 10'(s0_a_exponent + s0_b_exponent) - 127;
        s1_sign <= product_sign;

        s1_user <= s0_user;
        s1_dest <= s0_dest;
        s1_tlast <= s0_tlast;
    end


    /////////////////////////////////////////
    //         stage 2: mul mantisse       //
    /////////////////////////////////////////

    function automatic [4:0] trailing_zeros (
        input [23:0] value
    );
        trailing_zeros = 24;
        for(integer i = 23; i >= 0; i = i - 1)begin
            if(value[i]) trailing_zeros = 5'(i);
        end
    endfunction

    reg [47:0] s2_mantissa_result = 0;
    // the trailing zeros of the product are the ones of the two mantissas, counted while they are multiplied
    reg [5:0] s2_trailing_zeros = 0;
    reg stage_2_valid = 0;
    reg s2_special = 0;
    reg [31:0] s2_special_result = 0;

    reg s2_sign = 0;
    reg signed [9:0] s2_exponent = 0;

    reg [user_width-1:0] s2_user;
    reg [dest_width-1:0] s2_dest;
    reg s2_tlast;

    always_ff @(posedge clock) if(out.ready) begin
        stage_2_valid <= stage_1_valid;
        s2_special <= s1_special;
        s2_special_result <= s1_special_result;
        s2_exponent <= exponent_sum;
        s2_sign <= s1_sign;
        s2_mantissa_result <= s1_a_mantissa * s1_b_mantissa;
        s2_trailing_zeros <= 6'(trailing_zeros(s1_a_mantissa)) + 6'(trailing_zeros(s1_b_mantissa));

        s2_user <= s1_user;
        s2_dest <= s1_dest;
        s2_tlast <= s1_tlast;
    end


    /////////////////////////////////////////
    //     stage 3: normalize result       //
    /////////////////////////////////////////

    function automatic [5:0] msb_index (
        input [47:0] value
    );
        msb_index = 0;
        for(integer i = 0; i < 48; i = i + 1)begin
            if(value[i]) msb_index = i;
        end
    endfunction

    // the hidden bit of the shifted mantissa is bit 46, and the exponent goes down by the shift
    wire signed [9:0] shift;
    wire [46:0] shifted_mantissa;
    // set when bits that are not zero fall off the right
    wire shifted_sticky;

    generate
        if(FLUSH_DENORMALS)begin : flushed
            // both operands are normal numbers: the top bit of the product is bit 46 or bit 47
            wire product_above_two = s2_mantissa_result[47];
            assign shift = product_above_two ? -10'sd1 : 10'sd0;
            assign shifted_mantissa = product_above_two ? s2_mantissa_result[47:1] : s2_mantissa_result[46:0];
            assign shifted_sticky = product_above_two & s2_mantissa_result[0];
        end else begin : gradual_underflow
            // the hidden bit is moved to bit 46: a product of two normal numbers has it at 46 or at 47,
            // a denormal operand leaves it lower and it needs to be shifted left
            wire [5:0] product_msb;
            assign product_msb = msb_index(s2_mantissa_result);

            wire signed [9:0] left_shift;
            assign left_shift = 10'sd46 - $signed({4'b0, product_msb});

            // the exponent can not go below 1, a result that would need more is left denormal (hidden bit lower than 46)
            // when the exponent is already below 1 this is negative, the product is shifted right to make a denormal
            wire signed [9:0] max_left_shift;
            assign max_left_shift = s2_exponent - 10'sd1;

            assign shift = (left_shift > max_left_shift) ? max_left_shift : left_shift;

            wire [9:0] right_shift;
            assign right_shift = -shift;

            assign shifted_mantissa = shift < 0 ? 47'(s2_mantissa_result >> right_shift) : 47'(s2_mantissa_result << shift);

            // The bits that fall off the right go in the sticky bit. It does not wait for the shift above, which needs the
            // position of the top bit: the product is shifted right by what a denormal result needs when the exponent is below 1,
            // and otherwise only by one, when its bit 47 is set
            wire denormal_result = s2_exponent < 10'sd1;
            wire signed [9:0] denormal_shift = 10'sd1 - s2_exponent;
            assign shifted_sticky = denormal_result ? denormal_shift > $signed({4'b0, s2_trailing_zeros})
                                                    : s2_mantissa_result[47] & s2_mantissa_result[0];
        end
    endgenerate

    reg s3_sign = 0;
    reg stage_3_valid = 0;
    reg s3_special = 0;
    reg [31:0] s3_special_result = 0;
    reg signed [9:0] s3_exponent = 0;
    reg [46:0] s3_mantissa = 0;
    reg s3_sticky = 0;

    reg [user_width-1:0] s3_user;
    reg [dest_width-1:0] s3_dest;
    reg s3_tlast;

    always_ff @(posedge clock) if(out.ready) begin
        s3_sign <= s2_sign;
        stage_3_valid <= stage_2_valid;
        s3_special <= s2_special;
        s3_special_result <= s2_special_result;
        s3_exponent <= s2_exponent - shift;
        s3_mantissa <= shifted_mantissa;
        s3_sticky <= shifted_sticky;

        s3_user <= s2_user;
        s3_dest <= s2_dest;
        s3_tlast <= s2_tlast;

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

    // a mantissa that rounds up to 2.0 bumps the exponent
    wire carry;
    wire signed [9:0] rounded_exponent;
    assign carry = rounded_mantissa[24];
    assign rounded_exponent = s3_exponent + $signed({9'b0, carry});

    // the carry comes out of the 24 bit round add, so the exponent checks are evaluated for both of its values
    // from s3_exponent alone, in parallel with the add, and the carry only selects between the two results
    wire signed [9:0] exponent_c0 = s3_exponent;
    wire signed [9:0] exponent_c1 = s3_exponent + 10'sd1;

    wire overflow_c0 = exponent_c0 >= 10'sd255;
    wire overflow_c1 = exponent_c1 >= 10'sd255;
    wire underflow_c0 = FLUSH_DENORMALS && exponent_c0 <= 10'sd0;
    wire underflow_c1 = FLUSH_DENORMALS && exponent_c1 <= 10'sd0;

    wire overflow = carry ? overflow_c1 : overflow_c0;
    wire underflow = carry ? underflow_c1 : underflow_c0;
    wire [7:0] exponent_field = carry ? exponent_c1[7:0] : exponent_c0[7:0];

    always_ff @(posedge clock) if(out.ready) begin
        out.valid <= stage_3_valid;
        if(s3_special)begin
            out.data <= s3_special_result;
        end else if(overflow)begin
            // overflow, round to nearest gives infinity
            out.data <= {s3_sign, 8'hFF, 23'b0};
        end else if(underflow)begin
            out.data <= {s3_sign, 31'b0};
        end else begin
            // the exponent field is 0 for denormals, the hidden bit is 0 when the number is not normal
            out.data <= {s3_sign, (rounded_mantissa[23] | carry) ? exponent_field : 8'd0, rounded_mantissa[22:0]};
        end

        out.dest <= s3_dest;
        out.user <= s3_user;
        out.tlast <= s3_tlast;

    end

endmodule
