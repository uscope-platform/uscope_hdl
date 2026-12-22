// Copyright 2021 University of Nottingham Ningbo China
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

module fCore_registerFile #(
    parameter REGISTER_WIDTH = 32,
    EFI_IMPLEMENTED = 0,
    parameter ENABLE_DEBUG_INTERFACE = "FALSE"
)(
    input wire clock,
    input wire reset,
    
    input wire dma_enable,
    input wire [1:0] efi_enable,
    
    input wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] read_addr_a,
    output reg [REGISTER_WIDTH-1:0] read_data_a,

    input wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] read_addr_b,
    output reg [REGISTER_WIDTH-1:0] read_data_b,

    input wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] dma_read_addr,
    output reg [REGISTER_WIDTH-1:0] dma_read_data,

    input wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] efi_read_addr,
    output reg [REGISTER_WIDTH-1:0] efi_read_data,
    
    axi_stream.slave write_if,
    axi_stream.slave dma_write,
    axi_stream.slave efi_write,
    fcore_debug_if.slave debug_if
    );



    reg [REGISTER_WIDTH-1:0] ram_a_read_data;
    reg [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] ram_a_read_addr;

    reg [REGISTER_WIDTH-1:0] ram_b_read_data;
    reg [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] ram_b_read_addr;

    axi_stream #(
        .DATA_WIDTH(REGISTER_WIDTH),
        .DEST_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) ram_write_if();


    DP_RAM#(
        .DATA_WIDTH(REGISTER_WIDTH),
        .ADDR_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) mem_a (
        .clk(clock),
        .data_a(ram_write_if.data),
        .data_b(ram_a_read_data),
        .addr_a(ram_write_if.dest),
        .addr_b(ram_a_read_addr),
        .we_a(ram_write_if.valid),
        .en_b(1'b1)
    );


    DP_RAM#(
        .DATA_WIDTH(REGISTER_WIDTH),
        .ADDR_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) mem_b (
        .clk(clock),
        .data_a(ram_write_if.data),
        .data_b(ram_b_read_data),
        .addr_a(ram_write_if.dest),
        .addr_b(ram_b_read_addr),
        .we_a(ram_write_if.valid),
        .en_b(1'b1)
    );
    
    always_comb begin
        read_data_a <= ram_a_read_data;
        read_data_b <= ram_b_read_data;
        


        if(efi_enable[0] & EFI_IMPLEMENTED==1)begin
            if(efi_enable[1])begin
                ram_write_if.data <= efi_write.data;
                ram_write_if.dest <= efi_write.dest;
                ram_write_if.valid <= efi_write.valid;
                efi_read_data <= 0;
                ram_a_read_addr <= 0;
                ram_b_read_addr <= 0;
            end else begin
                ram_write_if.data <= 0;
                ram_write_if.dest <= 0;
                ram_write_if.valid <= 0;
                ram_a_read_addr <= efi_read_addr;
                ram_b_read_addr <= efi_read_addr;
                efi_read_data <= ram_a_read_data;
            end
            dma_read_data <= 0;
        end else if(dma_enable) begin
            efi_read_data <= 0;
            if(debug_if.write_mem)begin
                ram_write_if.data <= debug_if.write_val;
                ram_write_if.dest <= debug_if.mem_addr;
                ram_write_if.valid <= 1;
            end else begin
                ram_write_if.data <= dma_write.data;
                ram_write_if.dest <= dma_write.dest;
                ram_write_if.valid <= dma_write.valid;
            end

            ram_a_read_addr <= dma_read_addr;
            ram_b_read_addr <= debug_if.mem_addr;

            debug_if.read_val <= ram_b_read_data;
            dma_read_data <= ram_a_read_data;
            
        end else begin
            if(write_if.dest % fcore_types::REGISTER_FILE_DEPTH != 0)begin
                ram_write_if.data <= write_if.data;
            end else begin
                ram_write_if.data <= 0;
            end
            efi_read_data <= 0;
            ram_write_if.dest <= write_if.dest;
            ram_write_if.valid <= write_if.valid;
            ram_a_read_addr <= read_addr_a;
            ram_b_read_addr <= read_addr_b;
            dma_read_data <= 0;
        end
    end
    
    always_ff @(posedge clock)begin
        debug_if.read_valid <=debug_if.read_mem;
    end


endmodule
