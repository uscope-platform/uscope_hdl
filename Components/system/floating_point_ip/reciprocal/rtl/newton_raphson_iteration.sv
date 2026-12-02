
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

// One Newton-Raphson iteration: out = guess * (2 - in * guess), rounded to nearest.
// GUARD_BITS extra bits are kept in (2 - in * guess), which is where the precision is lost: 0 is the cheap path,
// about 15 makes the result off by one in only a few cases in a million
module newton_raphson_iteration #(
    parameter integer GUESS_WIDTH = 13,
    parameter integer MANTISSA_WIDTH = 24,
    parameter integer GUARD_BITS = 0,
    // bits kept below the mantissa in the output, for a rounding done by whoever uses the result
    parameter integer OUT_EXTRA_BITS = 0
)(
    input wire clock,
    input wire enable,
    input reg [GUESS_WIDTH-1:0] guess,
    input reg [MANTISSA_WIDTH-1:0] in,
    output reg [MANTISSA_WIDTH+OUT_EXTRA_BITS-1:0] out
);

    localparam CALC_WIDTH = GUESS_WIDTH + MANTISSA_WIDTH + GUARD_BITS + 3;

    localparam [CALC_WIDTH-1:0] TWO = CALC_WIDTH'(2) << (MANTISSA_WIDTH + 1 + GUARD_BITS);

    wire [MANTISSA_WIDTH+1+GUARD_BITS:0] truncated_intermediate = (CALC_WIDTH'(in) * guess) >> (GUESS_WIDTH - 2 - GUARD_BITS);

    wire [2*CALC_WIDTH-1:0] raw_iteration = (guess * (TWO - truncated_intermediate)) ;

    always_ff @(posedge clock) begin
        if(enable) begin
            // round to nearest: add half of the last bit that is dropped
            out <= (raw_iteration + ((2*CALC_WIDTH)'(1) << (GUESS_WIDTH + GUARD_BITS - OUT_EXTRA_BITS))) >> (GUESS_WIDTH + 1 + GUARD_BITS - OUT_EXTRA_BITS);
        end
    end

endmodule
