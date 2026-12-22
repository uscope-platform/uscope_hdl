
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

module fp_reciprocal #(
    // denormal inputs are treated as zero and results below the smallest normal number are flushed to zero,
    // instead of being handled: smaller and faster
    parameter FLUSH_DENORMALS = 0,
    // the result is correctly rounded. Without it there is no correction multiplier, and a result can be one unit in
    // the last place below the correctly rounded one. The latency is the same
    parameter EXACT_ROUNDING = 1
)(
    input wire clock,
    input wire reset,
    input wire enable,
    axi_stream.slave in,
    axi_stream.master out
);

    assign in.ready = out.ready;


    typedef enum logic [2:0] {
        regular,
        // the reciprocal of a power of two is exact, the iterations would give a mantissa just below 1.0 for it
        power_of_two,
        p_infinity,
        n_infinity,
        nan,
        p_zero,
        n_zero
    }fp_input_type;

    // The streams between the stages carry the mantissa and what the stage computes in data, and the sign, the exponent and
    // the type of the input, with the user of the input, in user. Every stage forwards dest, user and tlast with the data
    localparam META_WIDTH = 14;
    localparam USER_WIDTH = 32 + META_WIDTH;

    /////////////////////////////////////////
    //   stage 0: extract fp components    //
    /////////////////////////////////////////

    axi_stream #(.DATA_WIDTH(24), .USER_WIDTH(USER_WIDTH)) s0();

    // A denormal input is normalized: the mantissa is shifted left until its leading one is the hidden bit, the exponent
    // goes down by the same amount (it is 0 or negative, it is the one of a denormal with the bias of a normal number)
    wire input_is_denormal = in.data[30:23] == 8'b0;

    // flushed denormals need no normalization, and its logic is not built
    wire normalize = input_is_denormal && !FLUSH_DENORMALS;

    reg [4:0] leading_zeros;
    always_comb begin
        leading_zeros = 0;
        for(integer i = 0; i < 23; i = i + 1)begin
            if(in.data[i]) leading_zeros = 5'(22 - i);
        end
    end

    wire [23:0] input_mantissa = normalize ? {1'b0, in.data[22:0]} << (leading_zeros + 1) : {1'b1, in.data[22:0]};
    wire signed [9:0] input_exponent = normalize ? -10'(leading_zeros) : 10'(in.data[30:23]);

    fp_input_type input_type;
    always_comb begin
        if(in.data[30:23] == 8'hFF)begin
            if(in.data[22:0] != 0) begin
                input_type = nan;
            end else begin
                input_type = in.data[31] ? n_infinity : p_infinity;
            end
        end else if(in.data[30:0] == 0 || (FLUSH_DENORMALS && input_is_denormal))begin
            input_type = in.data[31] ? n_zero : p_zero;
        end else begin
            input_type = (input_mantissa[22:0] == 0) ? power_of_two : regular;
        end
    end

    initial s0.valid = 0;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s0.valid <= in.valid & enable;
            if(in.valid & enable)begin
                s0.data <= input_mantissa;
                // the exponent of the result of a mantissa below 1.0, the one of a mantissa of 1.0 is one higher
                s0.user <= {in.user, in.data[31], 10'sd253 - input_exponent, 3'(input_type)};
                s0.dest <= in.dest;
                s0.tlast <= in.tlast;
            end
        end
    end


    /////////////////////////////////////////
    //  stage 1: LUT based initial guess   //
    /////////////////////////////////////////

    axi_stream #(.DATA_WIDTH(24 + 13), .USER_WIDTH(USER_WIDTH)) s1();

    reciprocal_rom initial_values_rom (
        .clock(clock),
        .in(s0),
        .out(s1)
    );

    /////////////////////////////////////////
    //     stage 2: First NR iteration     //
    /////////////////////////////////////////

    axi_stream #(.DATA_WIDTH(24 + 24), .USER_WIDTH(USER_WIDTH)) s2();

    newton_raphson_iteration stage_1 (
        .clock(clock),
        .in(s1),
        .out(s2)
    );

    /////////////////////////////////////////
    //     stage 3: SECOND NR iteration    //
    /////////////////////////////////////////

    // Only the top bits of the first result are used as the guess: the iteration corrects what is cut, and with 17 bits
    // each of its multiplications fits in one DSP
    localparam GUESS_WIDTH = 17;

    axi_stream #(.DATA_WIDTH(24 + GUESS_WIDTH), .USER_WIDTH(USER_WIDTH)) s2_cut();

    assign s2.ready = s2_cut.ready;
    assign s2_cut.valid = s2.valid;
    assign s2_cut.data = {s2.data[24 +: 24], s2.data[23 -: GUESS_WIDTH]};
    assign s2_cut.dest = s2.dest;
    assign s2_cut.user = s2.user;
    assign s2_cut.tlast = s2.tlast;

    // The estimate has one bit below the mantissa. It is never below the real reciprocal rounded down to that bit,
    // and at most one step above it
    axi_stream #(.DATA_WIDTH(24 + 25), .USER_WIDTH(USER_WIDTH)) s3();

    newton_raphson_iteration #(
        .GUESS_WIDTH(GUESS_WIDTH),
        .MANTISSA_WIDTH(24),
        .GUARD_BITS(1),
        .OUT_EXTRA_BITS(1),
        // with the cut guess the error is between -5 and 1024, for every mantissa
        .ERROR_WIDTH(12)
    )stage_2 (
        .clock(clock),
        .in(s2_cut),
        .out(s3)
    );

    /////////////////////////////////////////
    //         stage 4: candidate          //
    /////////////////////////////////////////

    // The correction multiplier of the next stage is wider than a DSP. Its multiplication is split at this bit of the
    // candidate: what the bits above give is computed here, and the DSP of the next stage adds it to what the bits below
    // give. Otherwise the two parts are added in the fabric, after the DSP
    localparam SPLIT_BIT = 17;
    localparam HIGH_WIDTH = 25 - SPLIT_BIT;

    // the data is the candidate, above it the mantissa of the input, and above it the part of their product
    axi_stream #(.DATA_WIDTH(HIGH_WIDTH + 24 + 25), .USER_WIDTH(USER_WIDTH)) s4();

    assign s3.ready = s4.ready;

    wire [23:0] s3_input_mantissa = s3.data[25 +: 24];
    wire [24:0] s3_estimate = s3.data[24:0];
    wire s3_power_of_two = s3.user[2:0] == power_of_two;

    // a power of two is exactly 1.0 times a power of two: mantissa 1.0, and the exponent one higher than the one of the mantissas below 1.0
    wire signed [9:0] s3_exponent = $signed(s3.user[12:3]) + $signed({9'b0, s3_power_of_two});

    // a result below the smallest normal number is a denormal, it is rounded 1 or 2 bits higher
    wire [1:0] denormal_shift = (FLUSH_DENORMALS || s3_exponent > 0) ? 2'd0 : 2'(10'sd1 - s3_exponent);
    wire [24:0] candidate = (s3_power_of_two ? 25'h1000000 : s3_estimate) >> denormal_shift;

    wire [HIGH_WIDTH-1:0] s3_high_product;

    generate
        if(EXACT_ROUNDING)begin : high_part
            // only the bits that reach bit 24 of the whole product are needed
            assign s3_high_product = HIGH_WIDTH'(s3_input_mantissa[HIGH_WIDTH-1:0] * candidate[24:SPLIT_BIT]);
        end else begin : no_high_part
            assign s3_high_product = '0;
        end
    endgenerate

    initial s4.valid = 0;

    always_ff @(posedge clock) begin
        if(s4.ready) begin
            s4.valid <= s3.valid;
            s4.dest <= s3.dest;
            s4.user <= {s3.user[USER_WIDTH-1:13], s3_exponent, s3.user[2:0]};
            s4.tlast <= s3.tlast;
            s4.data <= {s3_high_product, s3_input_mantissa, candidate};
        end
    end

    /////////////////////////////////////////
    //        stage 5: rounding bit        //
    /////////////////////////////////////////

    // The reciprocal of a mantissa that is not a power of two never terminates, so there are no ties: the result is
    // rounded up when the real value has the bit below the last one of the mantissa set. The estimate, cut at that bit,
    // is the real value or one above it. The residual 2^(48 - shift) - mantissa * candidate tells which, it is smaller
    // than 2^24 in magnitude, so bit 24 of the product is its sign: set when the candidate is not above the real value,
    // and then adding it to the candidate and dropping the last bit rounds correctly in both cases.
    // Without EXACT_ROUNDING the bit is always 0, the candidate is only cut

    // the data is the candidate, and above it the rounding bit
    axi_stream #(.DATA_WIDTH(1 + 25), .USER_WIDTH(USER_WIDTH)) s5();

    assign s4.ready = s5.ready;

    wire [23:0] s4_input_mantissa = s4.data[25 +: 24];
    wire [24:0] s4_candidate = s4.data[24:0];
    wire [HIGH_WIDTH-1:0] s4_high_product = s4.data[49 +: HIGH_WIDTH];

    wire rounding_bit;

    generate
        if(EXACT_ROUNDING)begin : exact_rounding
            // only the low bits of the product are needed
            (* use_dsp = "yes" *) wire [24:0] product = 25'(s4_input_mantissa) * s4_candidate[SPLIT_BIT-1:0]
                                                        + {s4_high_product, SPLIT_BIT'(0)};
            assign rounding_bit = product[24];
        end else begin : no_correction
            assign rounding_bit = 1'b0;
        end
    endgenerate

    initial s5.valid = 0;

    always_ff @(posedge clock) begin
        if(s5.ready) begin
            s5.valid <= s4.valid;
            s5.dest <= s4.dest;
            s5.user <= s4.user;
            s5.tlast <= s4.tlast;
            s5.data <= {rounding_bit, s4_candidate};
        end
    end

    assign s5.ready = out.ready;
    assign out.valid = s5.valid;
    assign out.dest = s5.dest;
    assign out.user = s5.user[USER_WIDTH-1:META_WIDTH];
    assign out.tlast = s5.tlast;

    wire result_sign = s5.user[13];
    wire signed [9:0] result_exponent = s5.user[12:3];
    fp_input_type result_in_type;
    assign result_in_type = fp_input_type'(s5.user[2:0]);

    // it never rounds up to 2.0, nor a denormal to the smallest normal number
    wire [23:0] rounded_mantissa = 24'((26'(s5.data[24:0]) + 26'(s5.data[25])) >> 1);

    always_comb begin
        if(result_in_type == nan)begin
            out.data = {result_sign, 8'hFF, 23'h1};
        end else if(result_in_type == p_infinity)begin
            out.data = {1'b0, 31'h0};
        end else if(result_in_type == n_infinity)begin
            out.data = {1'b1, 31'h0};
        end else if(result_in_type == p_zero)begin
            out.data = {1'b0,8'hFF, 23'h0};
        end else if(result_in_type == n_zero)begin
            out.data = {1'b1,8'hFF, 23'h0};
        end else begin
            if(result_exponent >= 255)begin
                // only reached by a denormal input
                out.data = {result_sign, 8'hFF, 23'h0};
            end else if(result_exponent > 0)begin
                out.data = {result_sign, result_exponent[7:0], rounded_mantissa[22:0]};
            end else begin
                out.data = {result_sign, FLUSH_DENORMALS ? 31'b0 : 31'(rounded_mantissa)};
            end
        end
    end


endmodule
