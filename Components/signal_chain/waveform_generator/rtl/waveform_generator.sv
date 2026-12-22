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
module waveform_generator #(
    parameter int N_OUTPUTS = 2,
    string SINE_OUTPUT_TYPE = "RAW",
    int TIMEBASE_WIDTH = 24
)(
    input wire clock,
    input wire reset,
    input wire trigger,
    output reg active,
    axi_lite.slave axi_in,
    axi_stream.master data_out
);

    localparam int N_PARAMETERS = 10;

    typedef struct packed {
        reg [15:0] rsvd_1; reg [15:0] active_channels;
        reg [29:0] rsvd_2; reg [1:0] shape;
        reg [23:0] rsvd_3; reg [7:0] output_selector;
        reg [0:N_PARAMETERS-1][31:0] parameters;
    } waveform_generator_registers;

    // a typed constant, Verilator can not take the pattern directly in the parameter list
    localparam waveform_generator_registers TRIGGERS = '{active_channels: 1, default: 0};
    
    waveform_generator_registers registers;

    wire latch_parameters;

    axil_simple_register_cu #(
        .READ_TYPE(waveform_generator_registers),
        .WRITE_TYPE(waveform_generator_registers),
        .ADDRESS_MASK('hff),
        .TRIGGER_MASK(TRIGGERS)
    ) CU (
        .clock(clock),
        .reset(reset),
        .input_registers(registers),
        .output_registers(registers),
        .trigger_out('{latch_parameters}),
        .axil(axi_in)
    );


    reg [1:0] shape [N_OUTPUTS];
    reg [31:0] parameters[N_OUTPUTS][N_PARAMETERS-1:0] = '{default:0};



    // some tools reject $bits() of an interface member in a parameter (HIERPARAM), so the width is taken from a local signal
    wire [$bits(data_out.data)-1:0] width_probe;
    localparam integer DATA_WIDTH = $bits(width_probe);

    axi_stream channel_out [N_OUTPUTS]();

    initial active = 0;


    genvar output_idx;
    genvar i;
    generate
        for ( i = 0; i<N_PARAMETERS; i++) begin
            always_ff @(posedge clock)begin
                if(latch_parameters)begin
                    parameters[registers.output_selector][i] <= registers.parameters[i];
                    shape[registers.output_selector] <= registers.shape;
                    active <= 1;
                end
            end
        end

        for (output_idx = 0; output_idx<N_OUTPUTS; output_idx++) begin

            // indexed by shape: 0 square, 1 sine, 2 triangle
            axi_stream #(.DATA_WIDTH(DATA_WIDTH)) shapes[3]();

            square_core #(
                .N_PARAMETERS(N_PARAMETERS),
                .TIMEBASE_WIDTH(TIMEBASE_WIDTH)
            )square_gen(
                .clock(clock),
                .reset(reset),
                .trigger(trigger & registers.active_channels>output_idx),
                .parameters(parameters[output_idx]),
                .data_out(shapes[0])
            );

            sine_core #(
                .N_PARAMETERS(N_PARAMETERS),
                .OUTPUT_TYPE(SINE_OUTPUT_TYPE),
                .TIMEBASE_WIDTH(TIMEBASE_WIDTH)
            )sine_gen(
                .clock(clock),
                .trigger(trigger & registers.active_channels>output_idx),
                .parameters(parameters[output_idx]),
                .data_out(shapes[1])
            );

            triangle_core #(
                .N_PARAMETERS(N_PARAMETERS),
                .TIMEBASE_WIDTH(TIMEBASE_WIDTH)
            )triangle_gen(
                .clock(clock),
                .reset(reset),
                .trigger(trigger & registers.active_channels>output_idx),
                .parameters(parameters[output_idx]),
                .data_out(shapes[2])
            );

            axi_stream_mux #(
                .N_STREAMS(3),
                .DATA_WIDTH(DATA_WIDTH),
                .DEST_WIDTH(32),
                .USER_WIDTH(32),
                .BUFFERED(0)
            ) output_selection (
                .clock(clock),
                .reset(reset),
                .address(shape[output_idx]),
                .stream_in(shapes),
                .stream_out(channel_out[output_idx])
            );
        end

    endgenerate

    axi_stream serialized_out();

    axi_stream_combiner #(
        .INPUT_DATA_WIDTH(DATA_WIDTH),
        .OUTPUT_DATA_WIDTH(DATA_WIDTH),
        .DEST_WIDTH(32),
        .USER_WIDTH(32),
        .N_STREAMS(N_OUTPUTS)
    ) UUT (
        .clock(clock),
        .reset(reset),
        .stream_in(channel_out),
        .stream_out(serialized_out)
    );


    assign serialized_out.ready = data_out.ready;

    reg [15:0] tlast_counter = 0;

    always_ff @( posedge clock ) begin
        data_out.data <= serialized_out.data;
        data_out.valid <= serialized_out.valid;
        data_out.dest <= serialized_out.dest;
        data_out.user <= serialized_out.user;

        if(serialized_out.valid == 0) begin
            data_out.tlast <= 0;
        end else begin
            if(tlast_counter == registers.active_channels-1) begin
                data_out.tlast <= 1;
                tlast_counter <= 0;
            end else begin
                tlast_counter <= tlast_counter+1;
            end
        end
    end

endmodule

 /**
    {
        "name": "waveform_generator",
        "alias": "waveform_generator",
        "type": "parametric_peripheral",
        "registers":[
            {
                "name": "enable",
                "n_regs": ["1"],
                "description": "Number of active channels: channels 0 to n-1 run and the rest are idle.",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "shape",
                "n_regs": ["1"],
                "description": "Shape of the selected channel",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "output_selector",
                "n_regs": ["1"],
                "description": "Select the output parameter to configure",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "param_$",
                "n_regs": ["N_PARAMETERS"],
                "description": "Shape dependent parameter # $",
                "direction": "RW",
                "fields":[]
            }
        ]
    }
 **/
