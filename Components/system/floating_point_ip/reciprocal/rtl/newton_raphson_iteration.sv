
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

// One Newton-Raphson iteration: result = guess * (2 - mantissa * guess), rounded to nearest.
// in.data is the mantissa and the guess, which is in the low bits. out.data is the mantissa and the result, in the low bits.
// dest, user and tlast go through
// GUARD_BITS extra bits are kept in (2 - mantissa * guess), which is where the precision is lost: 0 is the cheap path,
// about 15 makes the result off by one in only a few cases in a million
module newton_raphson_iteration #(
    parameter integer GUESS_WIDTH = 13,
    parameter integer MANTISSA_WIDTH = 24,
    parameter integer GUARD_BITS = 0,
    // bits kept below the mantissa in the result, for a rounding done by whoever uses it
    parameter integer OUT_EXTRA_BITS = 0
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

    localparam [CALC_WIDTH-1:0] TWO = CALC_WIDTH'(2) << (MANTISSA_WIDTH + 1 + GUARD_BITS);

    wire [MANTISSA_WIDTH+1+GUARD_BITS:0] truncated_intermediate = (CALC_WIDTH'(mantissa) * guess) >> (GUESS_WIDTH - 2 - GUARD_BITS);

    wire [2*CALC_WIDTH-1:0] raw_iteration = (guess * (TWO - truncated_intermediate)) ;

    // round to nearest: add half of the last bit that is dropped
    wire [2*CALC_WIDTH-1:0] rounded = (raw_iteration + ((2*CALC_WIDTH)'(1) << (GUESS_WIDTH + GUARD_BITS - OUT_EXTRA_BITS))) >> (GUESS_WIDTH + 1 + GUARD_BITS - OUT_EXTRA_BITS);

    initial out.valid = 0;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            out.valid <= in.valid;
            out.data <= {mantissa, rounded[RESULT_WIDTH-1:0]};
            out.dest <= in.dest;
            out.user <= in.user;
            out.tlast <= in.tlast;
        end
    end

endmodule
