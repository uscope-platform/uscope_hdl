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

package fcore_isa;
    parameter NOP = 0;    // 0x0
    parameter ADD = 1;    // 0x1
    parameter SUB = 2;    // 0x2
    parameter MUL = 3;    // 0x3
    parameter ITF = 4;    // 0x4
    parameter FTI = 5;    // 0x5
    parameter LFLAG = 7;  // 0x7
    parameter LDC = 6;    // 0x6
    parameter BGT = 8;    // 0x8
    parameter BLE = 9;    // 0x9
    parameter BEQ = 10;   // 0xa
    parameter BNE = 11;   // 0xb
    parameter STOP = 12;  // 0xc
    parameter LAND = 13;  // 0xd
    parameter LOR = 14;   // 0xe
    parameter LNOT = 15;  // 0xf
    parameter SATP = 16;  // 0x10
    parameter SATN = 17;  // 0x11
    parameter REC = 18;   // 0x12
    parameter POPCNT = 19;// 0x13
    parameter ABS = 20;   // 0x14
    parameter EFI = 21;   // 0x15
    parameter BSET = 22;  // 0x16
    parameter BSEL = 25;  // 0x19
    parameter LXOR = 26;  // 0x1a
    parameter CSEL = 27;  // 0x1b
endpackage


interface fcore_debug_if;
    logic [31:0] write_val; // REGISTER WRITE DATA
    logic [31:0] read_val;  // REGISTER READ DATA
    logic [15:0] mem_addr; // REGISTER ACCESS ADDRESS
    logic read_mem;  // REGISTER READ STROBE
    logic write_mem; // REGISTER WRITE STROBE
    logic read_valid; // REGISTER READ RESPONS ACKNOWLEDGE
    logic start;     // START CORE
    logic step;      // SINGLE STEP ADVANCE
    logic running;   // FLAG SHOWING THE CORE STATUS (STOP OR RUN)
    modport master(input read_valid, read_val, running, output write_val, mem_addr, read_mem, write_mem, start, step);
    modport slave (output read_valid, read_val, running, input  write_val, mem_addr, read_mem, write_mem, start, step);
endinterface //fcore_debug_if


package fcore_types;
    


    // Maximum number of supported channels

    localparam integer N_FLAGS = 16;
    localparam integer MAXIMUM_CHANNELS = 16;
    localparam integer REGISTER_FILE_DEPTH = 64;
    localparam integer OPCODE_WIDTH = 5;

    localparam integer BASE_REGISTER_ADDRESS_PORTION = $clog2(REGISTER_FILE_DEPTH);
    localparam integer CHANNEL_ADDRESS_PORTION = $clog2(MAXIMUM_CHANNELS);
    localparam integer REGISTER_ADDRESS_WIDTH = BASE_REGISTER_ADDRESS_PORTION+CHANNEL_ADDRESS_PORTION;

    localparam integer FLAG_ADDRESS_WIDTH = $clog2(N_FLAGS*MAXIMUM_CHANNELS);

    // Size of the register file
    localparam REGISTER_FILE_SIZE = REGISTER_FILE_DEPTH*MAXIMUM_CHANNELS;

    typedef enum bit [OPCODE_WIDTH-1:0] { 
        nop = 0,
        add = 1,
        sub = 2,
        mul = 3,
        itf = 4,
        fti = 5,
        ldc = 6,
        lflag = 7,
        bgt = 8,
        ble = 9,
        beq = 10,
        bne = 11,
        stop = 12,
        land = 13,
        lor = 14,
        lnot = 15,
        satp = 16,
        satn = 17,
        rec = 18,
        popcnt = 19,
        abs = 20,
        efi = 21,
        bset = 22,
        bsel = 25,
        lxor = 26,
        csel = 27
    } opcode_t;

    typedef struct packed {
        bit [FLAG_ADDRESS_WIDTH-1:0] address_a;
        bit [FLAG_ADDRESS_WIDTH-1:0] address_b;
        bit [FLAG_ADDRESS_WIDTH-1:0] destination_register;
        bit operand_a;
        bit operand_b;
        reg [3:0] truth_table;
        reg valid;
    } flag_operation;

    typedef struct packed {
        bit [REGISTER_ADDRESS_WIDTH-1:0] address_a;
        bit [REGISTER_ADDRESS_WIDTH-1:0] address_b;
        bit [REGISTER_ADDRESS_WIDTH-1:0] destination;
        bit [31:0] operand_a;
        bit [31:0] operand_b;
        opcode_t opcode;
        bit valid;
        bit common_a;
        bit common_b;
        bit[31:0] load_constant;
    } register_operation;

    typedef struct packed{
        bit [31:0] destination;
        bit [31:0] value;
        bit valid;
    } operation_result;

    // what the EFI handler needs, it is held until the next efi instruction
    typedef struct packed {
        bit [REGISTER_ADDRESS_WIDTH-1:0] arguments_base;
        bit [REGISTER_ADDRESS_WIDTH-1:0] return_base;
        bit [7:0] length;
    } efi_operation;

endpackage