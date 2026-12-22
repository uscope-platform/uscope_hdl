// Copyright 2025 Filippo Savi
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

`timescale 10ns / 1ns

// Applies a gain and then an offset to a stream of signed samples, one clock of latency
module signal_scaler(
    input wire clock,
    input wire signed [31:0] amplitude, 
    input wire signed [31:0] dc_offset,
    axi_stream.slave in,
    axi_stream.master out
);
    // some tools reject $bits() of an interface member in a parameter (HIERPARAM), so the width is taken from a local signal
    wire [$bits(in.data)-1:0] width_probe;
    localparam integer DATA_WIDTH = $bits(width_probe);

    localparam signed [DATA_WIDTH-1:0] MAX_VALUE = (1 << (DATA_WIDTH-1)) - 1;
    localparam signed [DATA_WIDTH-1:0] MIN_VALUE = -(1 << (DATA_WIDTH-1));


    reg signed [2*$bits(in.data)-1:0] product = 0;
    always_ff @(posedge clock) begin
        product <= $signed(in.data) * amplitude;
        out.valid <= in.valid;
        out.tlast <= in.tlast;
    end

    wire signed [$bits(in.data)-1:0] scaled = product[2*$bits(in.data)-2 -: $bits(in.data)];
    wire signed [$bits(in.data):0] sum = scaled + $bits(in.data)'(dc_offset);

    // the sum saturates instead of wrapping around
    always_comb begin
        if(sum > MAX_VALUE)
            out.data = MAX_VALUE;
        else if(sum < MIN_VALUE)
            out.data = MIN_VALUE;
        else
            out.data = $signed(sum[$bits(in.data)-1:0]);
    end

endmodule
