// Copyright 2026 University of Nottingham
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

module fCore_flagRegisters #(
    integer N_REGISTERS = 16, 
    integer N_CHANNELS = 16,
    integer REG_ADDR_WIDTH = 6,
    string ENABLE_DEBUG_INTERFACE = "FALSE"
)(
    input wire clock,
    input wire reset,
    input wire [31:0] read_addr,
    output reg read_data,
    
    axi_stream.slave write_if,
    fcore_debug_if.slave debug_if
);

    reg [N_REGISTERS*N_CHANNELS-1:0] flag_registers = '{default:0};

    wire [$clog2(N_REGISTERS*N_CHANNELS)-1:0] flag_write_address;
    assign flag_write_address = {(write_if.dest >> REG_ADDR_WIDTH), write_if.dest[3:0]};
    
    wire [$clog2(N_REGISTERS*N_CHANNELS)-1:0] flag_read_address;
    assign flag_read_address = {(read_addr >> REG_ADDR_WIDTH), read_addr[3:0]};

    always_ff @(posedge clock)begin
        if(write_if.valid)begin
            flag_registers[flag_write_address] <= write_if.data[0];
        end
    end

    always_comb begin
        read_data <= flag_registers[flag_read_address];
    end


endmodule
