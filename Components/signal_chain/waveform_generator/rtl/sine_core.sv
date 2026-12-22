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
module sine_core #(
    integer N_PARAMETERS = 16,
    integer PHASE_ACCUMULATOR_WIDTH = 16,
    integer TIMEBASE_WIDTH = 24,
    string OUTPUT_TYPE = "RAW"
)(
    input wire clock,
    input wire trigger,
    input wire [31:0] parameters[N_PARAMETERS-1:0],
    axi_stream.master data_out
);

    localparam integer LUT_DEPTH = 256;
    localparam LUT_ADDRESS_LSB = PHASE_ACCUMULATOR_WIDTH - 2 - $clog2(LUT_DEPTH); // The position of least significant bit of the LUT address, before the interpolator bits depends on how granular it is

    localparam integer lut_angle_width = OUTPUT_TYPE == "RAW" ? PHASE_ACCUMULATOR_WIDTH : PHASE_ACCUMULATOR_WIDTH-2;

    wire [31:0] dc_offset;
    assign dc_offset = parameters[0];

    wire [31:0] amplitude;
    assign amplitude = parameters[1];

    wire [31:0] phase_word;
    assign phase_word = parameters[2];

    wire [31:0] phase;
    assign phase = parameters[3];

    initial begin
        data_out.dest = 0;
        data_out.user = 0;
    end

    // some tools reject $bits() of an interface member in a parameter (HIERPARAM), so the width is taken from a local signal
    wire [$bits(data_out.data)-1:0] width_probe;
    localparam integer DATA_WIDTH = $bits(width_probe);

    reg [PHASE_ACCUMULATOR_WIDTH-1:0] angle = 0;
    wire [$bits(data_out.data)-1:0] raw_cos, raw_cos_next;

    reg [lut_angle_width-1:0] lut_angle;
    reg [1:0] interpolation_angle;
    wire signed [$bits(data_out.data)-1:0] refined_out;
    reg signed [$bits(data_out.data)-1:0] latched_cos_out;
 

     wire [PHASE_ACCUMULATOR_WIDTH-1:0] shifted_angle = angle + phase[PHASE_ACCUMULATOR_WIDTH-1:0];

    always_comb begin
        if(OUTPUT_TYPE == "INTERPOLATED")begin
            lut_angle = shifted_angle[PHASE_ACCUMULATOR_WIDTH-1:2];
            interpolation_angle = shifted_angle[LUT_ADDRESS_LSB-1 -: 2];
        end else begin
            lut_angle = shifted_angle [PHASE_ACCUMULATOR_WIDTH-1:0];
        end
    end

   

    axi_stream #(.DATA_WIDTH(DATA_WIDTH)) unscaled_out();

    always_ff@(posedge clock) begin
        if(trigger)begin
            angle <= angle + phase_word;
            unscaled_out.valid <= 1;
            unscaled_out.tlast <= 1;
        end else begin
            unscaled_out.valid <= 0;
            unscaled_out.tlast <= 0;
        end
        latched_cos_out <= raw_cos;
    end



    assign unscaled_out.data = OUTPUT_TYPE == "INTERPOLATED" ? refined_out : latched_cos_out;


    signal_scaler scaler (
        .clock(clock),
        .amplitude(amplitude[$bits(data_out.data)-1:0]),
        .dc_offset(dc_offset[$bits(data_out.data)-1:0]),
        .in(unscaled_out),
        .out(data_out)
    );

    sine_lut #(
        .LUT_DEPTH(LUT_DEPTH),
        .INPUT_DATA_WIDTH(lut_angle_width),
        .OUTPUT_WIDTH(DATA_WIDTH)
    )lut (
        .angle(lut_angle),
        .cos(raw_cos),
        .cos_next(raw_cos_next)
    );

    interpolating_enhancer #(
        .DATA_WIDTH(DATA_WIDTH)
    )interpolation(
        .clock(clock),
        .cos(raw_cos),
        .cos_next(raw_cos_next),
        .selector(interpolation_angle),
        .cos_out(refined_out)
    );

    
endmodule
