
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

// One Newton-Raphson iteration: result = guess * (2 - mantissa * guess), rounded to nearest. It is computed as
// guess + guess * error, where error = 1 - mantissa * guess is small when the guess is good
// in.data is the mantissa and the guess, which is in the low bits. out.data is the mantissa and the result, in the low bits.
// dest, user and tlast go through
// GUARD_BITS extra bits are kept in the error, which is where the precision is lost
// ERROR_WIDTH is the width of the signed error, the default holds any value. A narrower one makes the second multiplier
// smaller, but an error that does not fit wraps around and the result is wrong
module newton_raphson_iteration #(
    parameter integer GUESS_WIDTH = 13,
    parameter integer MANTISSA_WIDTH = 24,
    parameter integer GUARD_BITS = 0,
    // bits kept below the mantissa in the result, for a rounding done by whoever uses it
    parameter integer OUT_EXTRA_BITS = 0,
    parameter integer ERROR_WIDTH = MANTISSA_WIDTH + GUARD_BITS + 3
)(
    input wire clock,
    axi_stream.slave in,
    axi_stream.master out
);

    assign in.ready = out.ready;

    localparam RESULT_WIDTH = MANTISSA_WIDTH + OUT_EXTRA_BITS;
    localparam CALC_WIDTH = GUESS_WIDTH + MANTISSA_WIDTH + GUARD_BITS + 3;

    wire [MANTISSA_WIDTH-1:0] mantissa = in.data[GUESS_WIDTH +: MANTISSA_WIDTH];
    wire [GUESS_WIDTH-1:0] guess = in.data[GUESS_WIDTH-1:0];

    localparam [CALC_WIDTH-1:0] ONE = CALC_WIDTH'(1) << (MANTISSA_WIDTH + 1 + GUARD_BITS);

    // The error is ONE minus the product cut by CUT_BITS. It is computed before cutting, as one multiply and subtract,
    // which fits in the DSP of the multiplier together with the register that ends the first clock. The bits below
    // the cut are all set in the minuend, so they give no borrow and the result is the same as cutting first
    localparam CUT_BITS = GUESS_WIDTH - 2 - GUARD_BITS;
    localparam DIFFERENCE_WIDTH = CUT_BITS + ERROR_WIDTH;
    localparam [CALC_WIDTH-1:0] MINUEND = (ONE << CUT_BITS) | ((CALC_WIDTH'(1) << CUT_BITS) - 1);

    // only the low bits of the difference are needed
    wire [DIFFERENCE_WIDTH-1:0] difference = DIFFERENCE_WIDTH'(MINUEND - CALC_WIDTH'(mantissa) * guess);

    // the iteration is split in two clocks, the guess and the mantissa follow the error
    axi_stream #(
        .DATA_WIDTH(ERROR_WIDTH),
        .USER_WIDTH(in.USER_WIDTH),
        .DEST_WIDTH(in.DEST_WIDTH)
    ) interstage();
    reg [DIFFERENCE_WIDTH-1:0] interstage_difference;
    assign interstage.data = interstage_difference[CUT_BITS +: ERROR_WIDTH];
    reg [GUESS_WIDTH-1:0] interstage_guess;
    reg [MANTISSA_WIDTH-1:0] interstage_mantissa;

    wire signed [ERROR_WIDTH-1:0] interstage_error = interstage.data;
    wire signed [GUESS_WIDTH+ERROR_WIDTH:0] correction = $signed({1'b0, interstage_guess}) * interstage_error;

    wire [CALC_WIDTH-1:0] raw_iteration = (CALC_WIDTH'(interstage_guess) << (MANTISSA_WIDTH + 1 + GUARD_BITS)) + CALC_WIDTH'(correction);

    // round to nearest: add half of the last bit that is dropped
    wire [CALC_WIDTH-1:0] rounded = (raw_iteration + (CALC_WIDTH'(1) << (GUESS_WIDTH + GUARD_BITS - OUT_EXTRA_BITS))) >> (GUESS_WIDTH + 1 + GUARD_BITS - OUT_EXTRA_BITS);

    initial interstage.valid = 0;
    initial out.valid = 0;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            interstage.valid <= in.valid;
            out.valid <= interstage.valid;

            interstage.dest <= in.dest;
            out.dest <= interstage.dest;

            interstage.user <= in.user;
            out.user <= interstage.user;

            interstage.tlast <= in.tlast;
            out.tlast <= interstage.tlast;

            interstage_difference <= difference;
            interstage_guess <= guess;
            interstage_mantissa <= mantissa;
            out.data <= {interstage_mantissa, rounded[RESULT_WIDTH-1:0]};
        end
    end

endmodule
