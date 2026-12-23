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

module fCore_decoder #(
    parameter integer INSTRUCTION_WIDTH = 16,
    integer DATAPATH_WIDTH = 16,
    integer PC_WIDTH = 12,
    integer HALT_ON_FAULT = 0
)(
    input wire clock,
    input wire reset,
    input wire enable,
    input wire [$clog2(fcore_types::MAXIMUM_CHANNELS+1)-1:0] n_channels,
    input wire [INSTRUCTION_WIDTH-1:0] load_data,
    output reg core_stop,
    output reg fault,
    output fcore_types::flag_operation flag_op,
    output fcore_types::register_operation reg_op,
    axi_stream.slave instruction_stream,
    output fcore_types::efi_operation efi_op
    );

    //fcore_operations current_operation;




    fcore_types::opcode_t opcode;
    assign opcode = fcore_types::opcode_t'(instruction_stream.data[fcore_types::OPCODE_WIDTH-1:0]);


    wire [fcore_types::BASE_REGISTER_ADDRESS_PORTION-1:0] operand_a;
    assign operand_a = instruction_stream.data[fcore_types::OPCODE_WIDTH +: fcore_types::BASE_REGISTER_ADDRESS_PORTION];

    wire [fcore_types::BASE_REGISTER_ADDRESS_PORTION-1:0] operand_b;
    assign operand_b = instruction_stream.data[fcore_types::OPCODE_WIDTH +fcore_types::BASE_REGISTER_ADDRESS_PORTION +: fcore_types::BASE_REGISTER_ADDRESS_PORTION];

    wire [fcore_types::BASE_REGISTER_ADDRESS_PORTION-1:0] alu_dest;
    assign alu_dest  = instruction_stream.data[fcore_types::OPCODE_WIDTH + 2*fcore_types::BASE_REGISTER_ADDRESS_PORTION +: fcore_types::BASE_REGISTER_ADDRESS_PORTION];

    wire common_io_a, common_io_b;
    assign common_io_a = instruction_stream.data[(fcore_types::OPCODE_WIDTH+3*fcore_types::BASE_REGISTER_ADDRESS_PORTION-1)+1];
    assign common_io_b = instruction_stream.data[(fcore_types::OPCODE_WIDTH+3*fcore_types::BASE_REGISTER_ADDRESS_PORTION-1)+2];

    wire [3:0] flag_sel;
    assign flag_sel = instruction_stream.data[fcore_types::OPCODE_WIDTH + 3*fcore_types::BASE_REGISTER_ADDRESS_PORTION + 2 +: 4];

    wire [fcore_types::CHANNEL_ADDRESS_PORTION-1:0] channel_address;
    assign channel_address = instruction_stream.dest;

    wire [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] channel_offset = 2**fcore_types::BASE_REGISTER_ADDRESS_PORTION*channel_address;

    initial begin
        flag_op.address_a = 0;
        flag_op.address_b = 0;
        flag_op.valid = 0;
        flag_op.destination_register = 0;
        flag_op.truth_table = 0;
    end

    always@(posedge clock)begin
        core_stop <= 0;
        fault <= 0;
        flag_op.valid <= 0;
        reg_op.valid <= 0;
        reg_op.opcode <= opcode;
        if(enable)begin
            case(opcode)
                fcore_types::add: begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::sub: begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::mul: begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::rec: begin
                    reg_op.common_a <= common_io_a;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.destination <= operand_b+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::fti:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.destination <= operand_b+channel_offset;
                    reg_op.valid <= 1;  
                end
                fcore_types::itf:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.destination <= operand_b+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::lflag:begin
                    // the flags to read, the result and its destination come out of the flag file and the streams together
                    flag_op.address_a <= {channel_address, operand_a[3:0]};
                    flag_op.address_b <= {channel_address, operand_b[3:0]};
                    flag_op.valid <= 1;
                    flag_op.destination_register <= {channel_address, alu_dest[3:0]};
                    flag_op.truth_table <= flag_sel;  // truth table of the function: result = flag_sel[{flag_a, flag_b}]
                end
                fcore_types::ldc:begin
                    reg_op.load_constant <= load_data;
                    reg_op.destination <= operand_a+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::bgt:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= {channel_address, alu_dest[3:0]};
                    reg_op.valid <= 1;
                end
                fcore_types::ble:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= {channel_address, alu_dest[3:0]};
                    reg_op.valid <= 1;
                end
                fcore_types::beq:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= {channel_address, alu_dest[3:0]};
                    reg_op.valid <= 1;
                end
                fcore_types::bne:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= {channel_address, alu_dest[3:0]};
                    reg_op.valid <= 1;
                end
                fcore_types::csel: begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                    flag_op.address_a <= {channel_address, flag_sel};
                end
                fcore_types::popcnt:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.destination <= operand_b+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::abs:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.destination <= operand_b+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::land:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::lor:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::lxor:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::bset:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                    flag_op.address_a <= {channel_address, flag_sel};
                end
                fcore_types::bsel:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::lnot:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.destination <= operand_b+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::satp:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::satn:begin
                    reg_op.common_a <= common_io_a;
                    reg_op.common_b <= common_io_b;
                    reg_op.address_a <= operand_a+channel_offset;
                    reg_op.address_b <= operand_b+channel_offset;
                    reg_op.destination <= alu_dest+channel_offset;
                    reg_op.valid <= 1;
                end
                fcore_types::efi:begin
                    // not cleared with the rest: the handler reads it some clocks after the decode
                    efi_op.arguments_base <= operand_a;
                    efi_op.length <= operand_b;
                    efi_op.return_base <= alu_dest;
                end
                fcore_types::stop:begin
                    core_stop <= 1;
                end         
                fcore_types::nop: begin
                    reg_op <= '0;
                end
                default: begin
                    reg_op <= '0;
                    fault <= 1;
                    if(HALT_ON_FAULT) core_stop<= 1;
                end
            endcase
        end else begin
            reg_op <= '0;
        end

    end


endmodule
