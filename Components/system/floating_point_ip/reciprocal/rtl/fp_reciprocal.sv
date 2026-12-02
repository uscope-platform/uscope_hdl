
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
    integer GUARD_BITS = 22,
    // denormal inputs are treated as zero and results below the smallest normal number are flushed to zero,
    // instead of being handled: smaller and faster
    parameter FLUSH_DENORMALS = 0,
    // the result is rounded once, in the last stage, from bits the iteration keeps below the mantissa. Off, the iteration
    // rounds to 24 bits and a denormal result is rounded a second time when it is shifted: smaller, but it can be off by one
    parameter SINGLE_ROUNDING = 1,
    // the result is corrected with an exact check of the iteration's estimate, so that it is always correctly rounded.
    // One more clock of latency and one more multiplier, it needs SINGLE_ROUNDING
    parameter EXACT_ROUNDING = 1
)(
    input wire clock,
    input wire reset,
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

    /////////////////////////////////////////
    //   stage 0: extract fp components    //
    /////////////////////////////////////////

    reg s0_sign = 0;
    reg signed [9:0] s0_exponent = 0;
    reg [23:0] s0_mantissa = 0;

    reg s0_valid = 0;

    // A denormal input is normalized: the mantissa is shifted left until its leading one is the hidden bit, the exponent
    // goes down by the same amount (it is 0 or negative, it is the one of a denormal with the bias of a normal number)
    wire input_is_denormal = in.data[30:23] == 8'b0;

    reg [4:0] leading_zeros;
    always_comb begin
        leading_zeros = 0;
        for(integer i = 0; i < 23; i = i + 1)begin
            if(in.data[i]) leading_zeros = 5'(22 - i);
        end
    end

    wire [23:0] input_mantissa = input_is_denormal ? {1'b0, in.data[22:0]} << (leading_zeros + 1) : {1'b1, in.data[22:0]};
    wire signed [9:0] input_exponent = input_is_denormal ? -10'(leading_zeros) : 10'(in.data[30:23]);
    fp_input_type s0_in_type = p_zero;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s0_valid <= in.valid;
            if(in.valid)begin
                s0_sign <= in.data[31];
                s0_exponent <= input_exponent;
                s0_mantissa <= input_mantissa;
                if(in.data[30:23] == 8'hFF)begin
                    if(in.data[22:0] != 0) begin
                        s0_in_type <= nan;
                    end else begin
                        if(in.data[31])  begin
                            s0_in_type <= n_infinity;
                        end else begin
                            s0_in_type <= p_infinity;
                        end
                    end  
                end else if(in.data[30:0] == 0 || (FLUSH_DENORMALS && input_is_denormal))begin
                        if(in.data[31])  begin
                            s0_in_type <= n_zero;
                        end else begin
                            s0_in_type <= p_zero;
                        end
                end else begin
                    s0_in_type <= (input_mantissa[22:0] == 0) ? power_of_two : regular;
                end
                end
        end
    end


    /////////////////////////////////////////
    //  stage 1: LUT based initial guess   //
    /////////////////////////////////////////

    reg [12:0] initial_guess;

    reciprocal_rom initial_values_rom (
        .clock(clock),
        .enable(out.ready),
        .in(s0_mantissa),
        .out(initial_guess)
    );

    reg [23:0] s1_mantissa = 0;
    reg signed [9:0] s1_exponent = 0;
    reg s1_valid, s1_sign;
    fp_input_type s1_in_type;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s1_valid <= s0_valid;
            s1_sign <= s0_sign;
            s1_in_type <= s0_in_type;
            s1_mantissa <= s0_mantissa;
            s1_exponent <= 10'sd253 - s0_exponent;
        end
    end
    /////////////////////////////////////////
    //     stage 2: First NR iteration     //
    /////////////////////////////////////////

    reg [23:0] s2_intermediate;

    newton_raphson_iteration stage_1 (
        .clock(clock),
        .enable(out.ready),
        .in(s1_mantissa),
        .guess(initial_guess),
        .out(s2_intermediate)
    );

    reg [23:0] s2_mantissa;
    reg signed [9:0] s2_exponent = 0;
    reg s2_valid, s2_sign;
    fp_input_type s2_in_type;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s2_valid <= s1_valid;
            s2_sign <= s1_sign;
            s2_in_type <= s1_in_type;
            s2_mantissa <= s1_mantissa;
            s2_exponent <= s1_exponent;
        end
    end


    /////////////////////////////////////////
    //     stage 2: SECOND NR iteration    //
    /////////////////////////////////////////

    // the bits the iteration keeps below the mantissa are as many as it has guard bits, the more there are the fewer
    // results are within the error of the iteration of a rounding boundary
    localparam EXTRA_BITS = SINGLE_ROUNDING ? GUARD_BITS : 0;
    reg [23+EXTRA_BITS:0] s3_mantissa;

    newton_raphson_iteration #(
        .GUESS_WIDTH(24),
        .MANTISSA_WIDTH(24),
        .GUARD_BITS(GUARD_BITS),
        .OUT_EXTRA_BITS(EXTRA_BITS)
    )stage_2 (
        .clock(clock),
        .enable(out.ready),
        .in(s2_mantissa),
        .guess(s2_intermediate),
        .out(s3_mantissa)
    );

    reg s3_valid, s3_sign;
    reg signed [9:0] s3_exponent = 0;
    fp_input_type s3_in_type;
    reg [23:0] s3_input_mantissa;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s3_valid <= s2_valid;
            s3_sign <= s2_sign;
            s3_in_type <= s2_in_type;
            s3_exponent <= s2_exponent;
            s3_input_mantissa <= s2_mantissa;
        end
    end

    /////////////////////////////////////////
    //   stage 4: exact correction (opt)   //
    /////////////////////////////////////////

    logic result_valid, result_sign;
    logic signed [9:0] result_exponent;
    fp_input_type result_in_type;
    logic [23+EXTRA_BITS:0] result_mantissa;
    // the real result is above the mantissa, the iteration is never exact if nothing says otherwise
    logic result_inexact;

    generate
        if(EXACT_ROUNDING)begin : exact_rounding
            // The residual 1 - mantissa * estimate, with an exact product, is positive when the estimate is below the real
            // reciprocal. The estimate is moved to the biggest value not above it, and the residual says if the real
            // reciprocal is above that: the guard and sticky bit of the rounding are exact
            localparam PRODUCT_WIDTH = 24 + 24 + EXTRA_BITS + 2;
            localparam [PRODUCT_WIDTH-1:0] ONE = PRODUCT_WIDTH'(1) << (23 + 24 + EXTRA_BITS);

            wire signed [PRODUCT_WIDTH-1:0] mantissa_signed = $signed(PRODUCT_WIDTH'(s3_input_mantissa));
            wire signed [PRODUCT_WIDTH-1:0] residual = $signed(ONE) - mantissa_signed * $signed(PRODUCT_WIDTH'(s3_mantissa));

            always_ff @(posedge clock) begin
                if(out.ready) begin
                    if(residual < 0)begin
                        result_mantissa <= s3_mantissa - 1;
                        result_inexact <= (residual + mantissa_signed) != 0;
                    end else if(residual >= mantissa_signed)begin
                        result_mantissa <= s3_mantissa + 1;
                        result_inexact <= (residual - mantissa_signed) != 0;
                    end else begin
                        result_mantissa <= s3_mantissa;
                        result_inexact <= residual != 0;
                    end
                end
            end

            always_ff @(posedge clock) begin
                if(out.ready) begin
                    result_valid <= s3_valid;
                    result_sign <= s3_sign;
                    result_in_type <= s3_in_type;
                    result_exponent <= s3_exponent;
                end
            end
        end else begin : no_correction
            assign result_valid = s3_valid;
            assign result_sign = s3_sign;
            assign result_in_type = s3_in_type;
            assign result_exponent = s3_exponent;
            assign result_mantissa = s3_mantissa;
            assign result_inexact = 1'b1;
        end
    endgenerate

    assign out.valid = result_valid;

    // a power of two is exactly 1.0 times a power of two: mantissa 1.0, and the exponent one higher than the one of the mantissas below 1.0
    wire [23+EXTRA_BITS:0] final_mantissa = result_in_type == power_of_two ? ((24 + EXTRA_BITS)'(24'h800000) << EXTRA_BITS) : result_mantissa;
    wire signed [9:0] final_exponent = result_in_type == power_of_two ? result_exponent + 10'sd1 : result_exponent;

    // The rounding to nearest even: the extra bits are dropped, and a result below the smallest normal number is
    // shifted right (1 or 2 bits) to be a denormal. A round up to 1.0 sets bit 24, and one of a denormal to the smallest
    // normal number carries into the exponent field when the result is packed
    wire [1:0] denormal_shift = (final_exponent > 0) ? 2'd0 : 2'(1 - final_exponent);
    localparam DROPPED_WIDTH = $clog2(EXTRA_BITS + 3);
    wire [DROPPED_WIDTH-1:0] dropped = DROPPED_WIDTH'(EXTRA_BITS) + DROPPED_WIDTH'(denormal_shift);
    wire [23:0] shifted_mantissa = 24'(final_mantissa >> dropped);
    wire guard = (dropped != 0) & final_mantissa[dropped - 1];
    wire [23+EXTRA_BITS:0] sticky_mask = ((24 + EXTRA_BITS)'(1) << (dropped - 1)) - 1;
    // without the correction the iteration is never exact, a value that looks like a tie is above the real one: it is rounded up
    wire sticky = (SINGLE_ROUNDING & result_inexact) | ((dropped > 1) & |(final_mantissa & sticky_mask));
    wire round_up = guard & (sticky | shifted_mantissa[0]);
    wire [24:0] rounded_mantissa = 25'(shifted_mantissa) + 25'(round_up);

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
            if(final_exponent >= 255)begin
                // only reached by a denormal input
                out.data = {result_sign, 8'hFF, 23'h0};
            end else if(final_exponent > 0)begin
                if(rounded_mantissa[24])begin
                    out.data = {result_sign, final_exponent[7:0] + 8'd1, 23'h0};
                end else begin
                    out.data = {result_sign, final_exponent[7:0], rounded_mantissa[22:0]};
                end
            end else begin
                out.data = {result_sign, FLUSH_DENORMALS ? 31'b0 : 31'(rounded_mantissa)};
            end
        end
    end

    assign out.dest = 0;
    assign out.user = 0;
    assign out.tlast = 0;


endmodule
