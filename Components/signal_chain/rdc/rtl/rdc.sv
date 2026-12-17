// Copyright 2023 Filippo Savi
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

module rdc #(
)(
    input wire clock,
    input wire reset,
    output reg excitation,
    axi_stream.slave analog_in,
    axi_stream.slave angle,
    axi_stream.slave control,
    axi_lite.slave axi_in
);


    typedef struct packed {
        reg [31:0] offset;
        reg [31:0] dds_divider;
        reg [31:0] dds_phase_word;
        reg [31:0] modulator_divider;
    } rdc_registers;

    rdc_registers registers;

    axil_simple_register_cu #(
        .READ_TYPE(rdc_registers),
        .WRITE_TYPE(rdc_registers),
        .REGISTERS_WIDTH(32),
        .ADDRESS_MASK('hff)
    ) CU (
        .clock(clock),
        .reset(reset),
        .input_registers(registers),
        .output_registers(registers),
        .axil(axi_in)
    );


    //TODO: WIRE UP RDC CORE TO THE AXI INTERFACE



    reg [7:0] trg_counter = 0;
    reg [7:0] mod_counter = 0;
    reg dds_trigger = 0;
    reg mod_trigger = 0;
    
    always_ff @(posedge clock)begin
        
        if(trg_counter == registers.dds_divider-1)begin
            trg_counter <= 0;
            dds_trigger <= 1;
        end else begin
            dds_trigger <= 0;
            trg_counter <= trg_counter +1;
        end
         
        if(mod_counter == registers.modulator_divider-1 || registers.modulator_divider == 0)begin
            mod_counter <= 0;
            mod_trigger <= 1;
        end else begin
            mod_trigger <= 0;
            mod_counter <= mod_counter +1;
        end
    end


    axi_stream #(.DATA_WIDTH(16)) excitation_sine();

    wire [31:0] dds_parameters [15:0];
    
    assign dds_parameters[0] = registers.offset;
    assign dds_parameters[1] = 32768;
    assign dds_parameters[2] = registers.dds_phase_word;
    assign dds_parameters[3] = 0;

    sine_core dds (
        .clock(clock),
        .trigger(dds_trigger),
        .parameters(dds_parameters),
        .data_out(excitation_sine)
    );


    sigma_delta_modulator #(
        .GUARD_BITS(18)
    ) dac_core (
        .clock(clock),
        .reset(reset),
        .modulator_clock(mod_trigger),
        .data_out(excitation),
        .data_in(excitation_sine)
    );

    axi_stream #(.DATA_WIDTH(16)) sin();
    axi_stream #(.DATA_WIDTH(16)) cos();
    axi_stream #(.DATA_WIDTH(16)) raw_angle();
    
    product_detector detector (
        .clock(clock),
        .reset(reset),
        .analog_in(analog_in),
        .excitation(excitation_sine),
        .sin(sin),
        .cos(cos)
    );


    CORDIC_atan #(
        .RESOLUTION(16),
        .OUTPUT_0_2PI(1)
    )atan(
        .clock(clock),
        .reset(reset),
        .x(sin), 
        .y(cos),
        .out(raw_angle)
    );

    assign raw_angle.ready = 1;
    
endmodule

 /**
    {
        "name": "rdc",
        "alias": "rdc",
        "type": "peripheral",
        "registers":[
            {
                "name": "offset",
                "offset": "0x0",
                "description": "Signed DC offset added to the excitation sine, in output LSBs (full scale is 32767)",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "dds_divider",
                "offset": "0x4",
                "description": "Clock cycles between DDS triggers",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "dds_phase_word",
                "offset": "0x8",
                "description": "DDS phase increment per trigger, excitation frequency = phase_word * trigger frequency / 65536",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "modulator_divider",
                "offset": "0xC",
                "description": "Clock cycles between sigma-delta modulator steps, minimum 2",
                "direction": "RW",
                "fields":[]
            }
        ]
    }
 **/
