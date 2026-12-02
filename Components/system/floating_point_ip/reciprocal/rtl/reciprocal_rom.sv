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


// The first guess of the reciprocal of a mantissa in [1, 2), from a table addressed by its top bits.
// in.data is the mantissa, out.data is the mantissa and the guess, which is in the low bits. dest, user and tlast go through
module reciprocal_rom #(
    parameter integer MANTISSA_WIDTH = 24,
    parameter integer N_BITS = 10,
    parameter integer OUTPUT_WIDTH = N_BITS + 3
)(
    input wire clock,
    axi_stream.slave in,
    axi_stream.master out
);

    assign in.ready = out.ready;

    typedef logic [OUTPUT_WIDTH-2:0] rom_t [2**N_BITS];

    function automatic rom_t gen_rom();
        rom_t   result;
        real    interval_start, interval_end, midpoint_rec;
        longint midpoint_rec_fixed, max_val;

         max_val = (longint'(1) << OUTPUT_WIDTH) - 1;
        for (int i = 0; i < 2**N_BITS; i++) begin
            interval_start = 1.0 + real'(i) / (2.0**N_BITS);
            interval_end = interval_start + 1.0 / (2.0**N_BITS); 
            midpoint_rec = 2.0 / (interval_start + interval_end);
            midpoint_rec_fixed = longint'(midpoint_rec * (2.0**OUTPUT_WIDTH));
            if (midpoint_rec_fixed >max_val) midpoint_rec_fixed = max_val;
            result[i] = midpoint_rec_fixed[OUTPUT_WIDTH-2:0];
        end
        return result;
    endfunction

    localparam rom_t ROM = gen_rom();

    wire [N_BITS-1:0] rom_address = in.data[MANTISSA_WIDTH-2 -:N_BITS];

    initial out.valid = 0;

    always_ff @(posedge clock) begin
        if(out.ready) begin
            out.valid <= in.valid;
            out.data <= {in.data[MANTISSA_WIDTH-1:0], 1'b1, ROM[rom_address]};
            out.dest <= in.dest;
            out.user <= in.user;
            out.tlast <= in.tlast;
        end
    end


endmodule
