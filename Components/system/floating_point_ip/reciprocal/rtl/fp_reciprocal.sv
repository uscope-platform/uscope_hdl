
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
    integer GUARD_BITS = 15
)(
    input wire clock,
    input wire reset,
    axi_stream.slave in,
    axi_stream.master out
);

    assign in.ready = out.ready;


    typedef enum logic [2:0] {
        regular,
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
    reg [7:0] s0_exponent = 0;
    reg [23:0] s0_mantissa = 0;

    reg s0_valid = 0;
    fp_input_type s0_in_type = p_zero;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s0_valid <= in.valid;
            if(in.valid)begin
                s0_sign <= in.data[31];
                s0_exponent <= in.data[30:23];
                s0_mantissa <= {in.data[30:23] != 0, in.data[22:0]};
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
                end else if(in.data[30:23] == 31'b0)begin // Denormal are lumped in to zero (as 1/denomal is still inf)
                        if(in.data[31])  begin
                            s0_in_type <= n_zero;
                        end else begin
                            s0_in_type <= p_zero;
                        end
                end else begin
                    s0_in_type <= regular;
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
    reg [7:0] s1_exponent = 0;
    reg s1_valid, s1_sign;
    fp_input_type s1_in_type;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            s1_valid <= s0_valid;
            s1_sign <= s0_sign;
            s1_in_type <= s0_in_type;
            s1_mantissa <= s0_mantissa;
            s1_exponent <= 8'd253 - s0_exponent;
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
    reg [7:0] s2_exponent = 0;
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

    reg [23:0] result_mantissa;

    newton_raphson_iteration #(
        .GUESS_WIDTH(24),
        .MANTISSA_WIDTH(24),
        .GUARD_BITS(GUARD_BITS)
    )stage_2 (
        .clock(clock),
        .enable(out.ready),
        .in(s2_mantissa),
        .guess(s2_intermediate),
        .out(result_mantissa)
    );

    reg result_sign;
    reg [7:0] result_exponent = 0;
    fp_input_type result_in_type;
    
    always_ff @(posedge clock) begin
        if(out.ready) begin
            out.valid <= s2_valid;
            result_sign <= s2_sign;
            result_in_type <= s2_in_type;
            result_exponent <= s2_exponent;
        end
    end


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
            out.data = {result_sign, result_exponent, result_mantissa[22:0]};
        end
    end

    assign out.dest = 0;
    assign out.user = 0;
    assign out.tlast = 0;


endmodule
