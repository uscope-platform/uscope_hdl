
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

module fp_add #(
    string FORWARD_USER = "A",
    string FORWARD_DEST = "A",
    string FORWARD_TLAST = "A"
)(
    input wire clock,
    axi_stream.slave in_a,
    axi_stream.slave in_b,
    axi_stream.slave operation,
    axi_stream.master out
);

    localparam dest_width = FORWARD_DEST == "A" ? in_a.DEST_WIDTH : in_b.DEST_WIDTH;
    localparam user_width = FORWARD_USER == "A" ? in_a.USER_WIDTH : in_b.USER_WIDTH;

    // out.ready enables the whole pipeline, when it is low every register holds its value
    // the three inputs are expected to be valid together
    assign in_a.ready = out.ready;
    assign in_b.ready = out.ready;
    assign operation.ready = out.ready;

    wire inputs_valid;
    assign inputs_valid = in_a.valid & in_b.valid & operation.valid;

    // infinities and NaNs skip the datapath, the result is decided on the inputs and carried to the output
    wire in_b_sign;
    assign in_b_sign = in_b.data[31] ^ operation.data[0];

    wire a_is_nan, a_is_infinity, b_is_nan, b_is_infinity;
    assign a_is_nan = (in_a.data[30:23] == 8'hFF) && (in_a.data[22:0] != 0);
    assign a_is_infinity = (in_a.data[30:23] == 8'hFF) && (in_a.data[22:0] == 0);
    assign b_is_nan = (in_b.data[30:23] == 8'hFF) && (in_b.data[22:0] != 0);
    assign b_is_infinity = (in_b.data[30:23] == 8'hFF) && (in_b.data[22:0] == 0);

    // an infinity minus itself is a NaN
    wire infinities_cancel;
    assign infinities_cancel = a_is_infinity & b_is_infinity & (in_a.data[31] != in_b_sign);

    reg [31:0] special_result;
    always_comb begin
        special_result = {in_b_sign, 8'hFF, 23'b0};
        if(a_is_infinity)begin
            special_result = {in_a.data[31], 8'hFF, 23'b0};
        end
        if(a_is_nan | b_is_nan | infinities_cancel)begin
            special_result = 32'h7FC00000;
        end
    end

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
    reg s0_special = 0;
    reg [31:0] s0_special_result = 0;

    reg [user_width-1:0] s0_user;
    reg [dest_width-1:0] s0_dest;
    reg s0_tlast;

    always_ff @(posedge clock) if(out.ready) begin
        stage_0_valid <= inputs_valid;
        s0_special <= (in_a.data[30:23] == 8'hFF) | (in_b.data[30:23] == 8'hFF);
        s0_special_result <= special_result;
        if(inputs_valid)begin
            s0_a_sign <= in_a.data[31];
            s0_a_exponent <= (in_a.data[30:23] == 0) ? 8'd1 : in_a.data[30:23];
            s0_a_mantissa <= {in_a.data[30:23] != 0, in_a.data[22:0]};

            s0_b_sign <= in_b_sign;
            s0_b_exponent <= (in_b.data[30:23] == 0) ? 8'd1 : in_b.data[30:23];
            s0_b_mantissa <= {in_b.data[30:23] != 0, in_b.data[22:0]};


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


        end
    end

    /////////////////////////////////////////
    //         stage 1: scale inputs       //
    /////////////////////////////////////////

    reg flip_operands;
    reg [7:0] exponent_difference;

    reg stage_1_valid = 0;
    reg s1_special = 0;
    reg [31:0] s1_special_result = 0;

    reg s1_a_sign = 0;
    reg [7:0] s1_a_exponent = 0;
    reg [23:0] s1_a_mantissa = 0;

    reg s1_b_sign = 0;
    reg [7:0] s1_b_exponent = 0;
    reg [23:0] s1_b_mantissa = 0;

    reg [user_width-1:0] s1_user;
    reg [dest_width-1:0] s1_dest;
    reg s1_tlast;

    always_ff @(posedge clock) if(out.ready) begin
        s1_a_sign <= s0_a_sign;
        s1_a_exponent <= s0_a_exponent;
        s1_a_mantissa <= s0_a_mantissa;
        
        s1_b_sign <= s0_b_sign;
        s1_b_exponent <= s0_b_exponent;
        s1_b_mantissa <= s0_b_mantissa;
        
        stage_1_valid <= stage_0_valid;
        s1_special <= s0_special;
        s1_special_result <= s0_special_result;
        if(s0_a_exponent>s0_b_exponent) begin
            flip_operands <= 0;
            exponent_difference <= s0_a_exponent - s0_b_exponent;
        end else if(s0_a_exponent == s0_b_exponent) begin
            flip_operands <= s0_a_mantissa<s0_b_mantissa;
            exponent_difference <= 0;
        end else begin
            exponent_difference <= s0_b_exponent - s0_a_exponent;
            flip_operands <= 1;
        end

        s1_user <= s0_user;
        s1_dest <= s0_dest;
        s1_tlast <= s0_tlast;
    end

    function automatic [4:0] trailing_zeros (
        input [23:0] mantissa
    );
        trailing_zeros = 24;
        for(integer i = 23; i >= 0; i = i - 1)begin
            if(mantissa[i]) trailing_zeros = i;
        end
    endfunction

    reg [23+3:0] shifted_mantissa_1;
    reg [23+3:0] shifted_mantissa_2;
    reg sticky;

    always_comb begin
        if(flip_operands)begin
            shifted_mantissa_1 = {s1_b_mantissa, 3'b0};
            shifted_mantissa_2 = {s1_a_mantissa, 3'b0} >> exponent_difference;
            sticky = (s1_a_mantissa != 0) && (exponent_difference > trailing_zeros(s1_a_mantissa) + 3);
        end else begin
            shifted_mantissa_1 = {s1_a_mantissa, 3'b0};
            shifted_mantissa_2 = {s1_b_mantissa, 3'b0} >> exponent_difference;
            sticky = (s1_b_mantissa != 0) && (exponent_difference > trailing_zeros(s1_b_mantissa) + 3);
        end
        shifted_mantissa_2[0] = shifted_mantissa_2[0] | sticky;
    end

    /////////////////////////////////////////
    //         stage 2: add mantisse       //
    /////////////////////////////////////////

  

    reg stage_2_valid = 0;
    reg s2_special = 0;
    reg [31:0] s2_special_result = 0;

    reg s2_sign = 0;
    reg s2_subtraction = 0;
    reg [7:0] s2_exponent = 0;

    reg [23+3+1:0] s2_result_mantissa = 0;

    reg [user_width-1:0] s2_user;
    reg [dest_width-1:0] s2_dest;
    reg s2_tlast;

    always_ff @(posedge clock) if(out.ready) begin
    
        s2_sign <= flip_operands ? s1_b_sign : s1_a_sign;
        s2_exponent <= flip_operands ? s1_b_exponent : s1_a_exponent;
        s2_subtraction <= s1_a_sign != s1_b_sign;

        stage_2_valid <= stage_1_valid;
        s2_special <= s1_special;
        s2_special_result <= s1_special_result;
        if(s1_a_sign == s1_b_sign)begin
            s2_result_mantissa <= shifted_mantissa_1 + shifted_mantissa_2;
        end else begin
            s2_result_mantissa <= shifted_mantissa_1 - shifted_mantissa_2;
        end

        s2_user <= s1_user;
        s2_dest <= s1_dest;
        s2_tlast <= s1_tlast;

    end

    /////////////////////////////////////////
    //     stage 3: normalize result       //
    /////////////////////////////////////////

    // distance of the leading one from bit 26, where the hidden bit is expected. Bit 27, the carry out of the add, is
    // handled on its own. 26 - i is a constant in every iteration, so this is not followed by a subtraction
    function automatic [4:0] leading_one_distance (
        input [26:0] value
    );
        leading_one_distance = 26;
        for(integer i = 0; i < 27; i = i + 1)begin
            if(value[i]) leading_one_distance = 26 - i;
        end
    endfunction

    wire [4:0] left_shift;
    assign left_shift = leading_one_distance(s2_result_mantissa[26:0]);

    // the exponent can not go below 1, a result that would need more is left denormal (hidden bit at 0)
    wire [7:0] max_left_shift;
    assign max_left_shift = s2_exponent - 8'd1;

    wire [4:0] shift;
    assign shift = (left_shift > max_left_shift) ? max_left_shift[4:0] : left_shift;

    reg stage_3_valid = 0;
    reg s3_special = 0;
    reg [31:0] s3_special_result = 0;
    reg s3_sign = 0;
    reg signed [9:0] s3_exponent = 0;
    reg [23+3:0] s3_mantissa = 0;

    reg [user_width-1:0] s3_user;
    reg [dest_width-1:0] s3_dest;
    reg s3_tlast;

    always_ff @(posedge clock) if(out.ready) begin
        stage_3_valid <= stage_2_valid;
        s3_special <= s2_special;
        s3_special_result <= s2_special_result;
        // an exact cancellation gives +0 in round to nearest
        if(s2_result_mantissa == 0 && s2_subtraction)begin
            s3_sign <= 0;
        end else begin
            s3_sign <= s2_sign;
        end
        if(s2_result_mantissa[27])begin
            // carry out: shift right by one, the bit that falls off goes in the sticky bit
            s3_mantissa <= {s2_result_mantissa[27:2], s2_result_mantissa[1] | s2_result_mantissa[0]};
            s3_exponent <= $signed({2'b0, s2_exponent}) + 10'sd1;
        end else begin
            // cancellation: shift left until the hidden bit is at bit 26
            s3_mantissa <= s2_result_mantissa << shift;
            s3_exponent <= $signed({2'b0, s2_exponent}) - $signed({5'b0, shift});
        end

        s3_user <= s2_user;
        s3_dest <= s2_dest;
        s3_tlast <= s2_tlast;
    end

    /////////////////////////////////////////
    //           stage 4: round            //
    /////////////////////////////////////////

    wire round_up;
    assign round_up = s3_mantissa[2] & (s3_mantissa[1] | s3_mantissa[0] | s3_mantissa[3]);

    wire [24:0] rounded_mantissa;
    assign rounded_mantissa = {1'b0, s3_mantissa[26:3]} + {24'b0, round_up};

    // a mantissa that rounds up to 2.0 bumps the exponent
    wire carry;
    wire signed [9:0] rounded_exponent;
    assign carry = rounded_mantissa[24];
    assign rounded_exponent = s3_exponent + $signed({9'b0, carry});

    always_ff @(posedge clock) if(out.ready) begin
        out.valid <= stage_3_valid;
        if(s3_special)begin
            out.data <= s3_special_result;
        end else if(rounded_exponent >= 10'sd255)begin
            // overflow, round to nearest gives infinity
            out.data <= {s3_sign, 8'hFF, 23'b0};
        end else if(carry)begin
            out.data <= {s3_sign, rounded_exponent[7:0], 23'b0};
        end else begin
            // the exponent field is 0 for denormals, the hidden bit is 0 when the number is not normal
            out.data <= {s3_sign, rounded_mantissa[23] ? rounded_exponent[7:0] : 8'd0, rounded_mantissa[22:0]};
        end

        out.dest <= s3_dest;
        out.user <= s3_user;
        out.tlast <= s3_tlast;
        
    end

endmodule
