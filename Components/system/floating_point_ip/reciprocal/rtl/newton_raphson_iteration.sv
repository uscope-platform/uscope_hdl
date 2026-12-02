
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

module newton_raphson_iteration #(
    parameter integer GUESS_WIDTH = 13,
    parameter integer MANTISSA_WIDTH = 24 
)(
    input wire clock,
    input wire enable,
    input reg [GUESS_WIDTH-1:0] guess,
    input reg [MANTISSA_WIDTH-1:0] in,
    output reg [MANTISSA_WIDTH-1:0] out
);

    localparam CALC_WIDTH = GUESS_WIDTH + MANTISSA_WIDTH + 3;

    localparam [CALC_WIDTH-1:0] TWO = CALC_WIDTH'(2) << (MANTISSA_WIDTH + 1);
    
    wire [MANTISSA_WIDTH+1:0] truncated_intermediate = (CALC_WIDTH'(in) * guess) >> (GUESS_WIDTH - 2);
    
    wire [2*CALC_WIDTH-1:0] raw_iteration = (guess * (TWO - truncated_intermediate)) ;
    
    always_ff @(posedge clock) begin
        if(enable) begin
            out <= raw_iteration >> (GUESS_WIDTH + 1);
        end
    end

endmodule
