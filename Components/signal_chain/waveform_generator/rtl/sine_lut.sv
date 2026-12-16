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

module sine_lut #(
    parameter LUT_DEPTH   = 9,
    parameter INPUT_DATA_WIDTH = 16,
    parameter OUTPUT_WIDTH  = 16
)(
    input  wire [INPUT_DATA_WIDTH-1:0] angle,
    output reg [OUTPUT_WIDTH-1:0] cos,
    output reg [OUTPUT_WIDTH-1:0] cos_next
);

    localparam real STEP   = (2*3.14159265358979323846/4.0) / LUT_DEPTH;


    if ((INPUT_DATA_WIDTH-2) <$clog2(LUT_DEPTH)) begin
        $error("PARAMETER ERROR: THE INPUT DATA WIDTH NEEDS TO BE BIGGER THAN THE LUT ADDRESS");
    end


    // one table entry ahead of angle, for the interpolation
    wire [INPUT_DATA_WIDTH-1:0] angle_next;
    assign angle_next = angle + (1 << (INPUT_DATA_WIDTH-2-$clog2(LUT_DEPTH)));

    logic [$clog2(LUT_DEPTH)-1:0] scaled_angle;
    logic [$clog2(LUT_DEPTH)-1:0] scaled_angle_next;
    assign scaled_angle = angle >> (INPUT_DATA_WIDTH-2-$clog2(LUT_DEPTH));
    assign scaled_angle_next = angle_next >> (INPUT_DATA_WIDTH-2-$clog2(LUT_DEPTH));

    logic [OUTPUT_WIDTH-1:0] rom [0:LUT_DEPTH-1];

    initial begin
        real init_angle;
        real value;
        int scaled;
        for (int i = 0; i < LUT_DEPTH; i++) begin
            init_angle = i * STEP;
            value = $cos(init_angle);
            scaled = $rtoi(value * (1 << (OUTPUT_WIDTH-1))-1);
            rom[i] = scaled[OUTPUT_WIDTH-1:0];
        end
    end

    // the mirrored quadrants read the table backwards: entry LUT_DEPTH-scaled_angle, whose index wraps to 0
    // when scaled_angle is 0. That one is cos(90 deg), which is not in the table
    wire [$clog2(LUT_DEPTH)-1:0] mirrored      = -scaled_angle;
    wire [$clog2(LUT_DEPTH)-1:0] mirrored_next = -scaled_angle_next;

    wire [OUTPUT_WIDTH-1:0] mirror_value      = scaled_angle      == 0 ? '0 : rom[mirrored];
    wire [OUTPUT_WIDTH-1:0] mirror_value_next = scaled_angle_next == 0 ? '0 : rom[mirrored_next];

    logic [1:0] sector;
    assign sector = angle[INPUT_DATA_WIDTH-1:INPUT_DATA_WIDTH-2];
    logic [1:0] sector_next;
    assign sector_next = angle_next[INPUT_DATA_WIDTH-1:INPUT_DATA_WIDTH-2];

    always_comb begin
        case (sector)
            0 : cos <= rom[scaled_angle];
            1 : cos <= -$signed(mirror_value);
            2 : cos <= -$signed(rom[scaled_angle]);
            3 : cos <= mirror_value;
        endcase

        case (sector_next)
            0 : cos_next <= rom[scaled_angle_next];
            1 : cos_next <= -$signed(mirror_value_next);
            2 : cos_next <= -$signed(rom[scaled_angle_next]);
            3 : cos_next <= mirror_value_next;
        endcase
    end



endmodule