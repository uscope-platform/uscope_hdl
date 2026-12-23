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
    
    // the addresses of the operands come in with the operation, and the operation goes out with the data of the
    // operands, one clock later: the read of the memories is registered
    input fcore_types::register_operation read_in,
    output fcore_types::register_operation read_out,

    input wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] dma_read_addr,
    output reg [REGISTER_WIDTH-1:0] dma_read_data,

    input wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] efi_read_addr,
    output reg [REGISTER_WIDTH-1:0] efi_read_data,
    
    input fcore_types::operation_result write_if,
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
    
    fcore_types::register_operation read_in_dly;

    always_ff @(posedge clock)begin
        read_in_dly <= read_in;
    end

    always_comb begin
        read_out = read_in_dly;
        read_out.operand_a = ram_a_read_data;
        read_out.operand_b = ram_b_read_data;
    end

    always_comb begin
        if(efi_enable[0] & EFI_IMPLEMENTED==1)begin
            if(efi_enable[1])begin
                ram_write_if.data = efi_write.data;
                ram_write_if.dest = efi_write.dest;
                ram_write_if.valid = efi_write.valid;
                efi_read_data = 0;
                ram_a_read_addr = 0;
                ram_b_read_addr = 0;
            end else begin
                ram_write_if.data = 0;
                ram_write_if.dest = 0;
                ram_write_if.valid = 0;
                ram_a_read_addr = efi_read_addr;
                ram_b_read_addr = efi_read_addr;
                efi_read_data = ram_a_read_data;
            end
            dma_read_data = 0;
        end else if(dma_enable) begin
            efi_read_data = 0;
            if(debug_if.write_mem)begin
                ram_write_if.data = debug_if.write_val;
                ram_write_if.dest = debug_if.mem_addr;
                ram_write_if.valid = 1;
            end else begin
                ram_write_if.data = dma_write.data;
                ram_write_if.dest = dma_write.dest;
                ram_write_if.valid = dma_write.valid;
            end

            ram_a_read_addr = dma_read_addr;
            ram_b_read_addr = debug_if.mem_addr;

            dma_read_data = ram_a_read_data;
            
        end else begin
            if(write_if.destination % fcore_types::REGISTER_FILE_DEPTH != 0)begin
                ram_write_if.data = write_if.value;
            end else begin
                ram_write_if.data = 0;
            end
            efi_read_data = 0;
            ram_write_if.dest = write_if.destination;
            ram_write_if.valid = write_if.valid;
            ram_a_read_addr = read_in.address_a;
            ram_b_read_addr = read_in.address_b;
            dma_read_data = 0;
        end
    end

    // always follows the memory: a read in the middle of an if is a latch, the debug bus reads it only while it owns the memory
    assign debug_if.read_val = ram_b_read_data;

    always_ff @(posedge clock)begin
        debug_if.read_valid <=debug_if.read_mem;
    end


endmodule
