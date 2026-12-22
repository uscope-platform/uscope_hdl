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

`timescale 10ns / 1ns
`include "axi_lite_BFM.svh"
`include "axi_full_bfm.svh"

// Basic check of every operation (but EFI): each one runs once and its result is compared with the expected one
module fCore_operations_tb();

    reg clock, reset, run, done, efi_start;

    axi_stream efi_arguments();
    axi_stream efi_results();

    axi_lite_BFM axil_bfm;
    axi_lite axi_master();

    axi_full_bfm #(.ADDR_WIDTH(32)) bfm_in;
    AXI #(.ADDR_WIDTH(32)) axi_programmer();
    AXI #(.ADDR_WIDTH(32)) fCore_programming_bus();

    axi_stream axis_dma_write();
    axi_stream dma_read_request();
    axi_stream dma_read_response();

    axi_xbar #(
        .NM(1),
        .NS(1),
        .ADDR_WIDTH(32),
        .SLAVE_ADDR('{0}),
        .SLAVE_MASK('{1{'hfF00000}})
    ) programming_interconnect  (
        .clock(clock),
        .reset(reset),
        .slaves('{axi_programmer}),
        .masters('{fCore_programming_bus})
    );

    fCore #(
        .FAST_DEBUG("TRUE"),
        .RECIPROCAL_PRESENT(1),
        .BITMANIP_IMPLEMENTED(1)
    ) uut(
        .clock(clock),
        .axi_clock(clock),
        .reset(reset),
        .reset_axi(reset),
        .run(run),
        .done(done),
        .efi_start(efi_start),
        .control_axi_in(axi_master),
        .axi(fCore_programming_bus),
        .axis_dma_write(axis_dma_write),
        .axis_dma_read_request(dma_read_request),
        .axis_dma_read_response(dma_read_response),
        .efi_arguments(efi_arguments),
        .efi_results(efi_results)
    );

    initial clock = 0;
    always #0.5 clock = ~clock;

    ////////////////////////////////////////
    //            PROGRAM                 //
    ////////////////////////////////////////

    localparam ADD = 1, SUB = 2, MUL = 3, ITF = 4, FTI = 5, LDC = 6, LFLAG = 7, BGT = 8, BLE = 9, BEQ = 10, BNE = 11,
               STOP = 12, LAND = 13, LOR = 14, LNOT = 15, SATP = 16, SATN = 17, REC = 18, POPCNT = 19, ABS = 20,
               BSET = 22, BSEL = 25, LXOR = 26, CSEL = 27;

    reg [31:0] prog [1023:0];
    integer prog_len = 0;

    task automatic word(input [31:0] value);
        prog[prog_len] = value;
        prog_len = prog_len + 1;
    endtask

    // the core does not stall, so every instruction is followed by enough nops for any unit to finish
    task automatic nops();
        repeat(10) word(0);
    endtask

    // one operand operations have their destination in b
    task automatic op(input [4:0] code, input [5:0] a, input [5:0] b, input [5:0] dest = 0, input [3:0] flag = 0);
        word({3'b0, flag, 2'b0, dest, b, a, code});
        nops();
    endtask

    task automatic ldc(input [5:0] dest, input [31:0] value);
        word({21'b0, dest, 5'(LDC)});
        word(value);
        nops();
    endtask

    initial begin
        // header: metadata, io map and common io, each closed by a separator
        word(32'hd0003);
        word(32'hc);
        word(32'h10002);
        word(32'h30004);
        word(32'hc);
        word(32'hc);

        ldc(1, $shortrealtobits(6.0));
        ldc(2, $shortrealtobits(2.0));
        ldc(3, $shortrealtobits(-3.0));
        ldc(4, 5);
        ldc(5, 32'h0000f0f0);
        ldc(6, 32'h0000ff00);
        ldc(7, 4);

        op(ADD,    1, 2, 10);
        op(SUB,    1, 2, 11);
        op(MUL,    1, 2, 12);
        op(ITF,    4, 13);
        op(FTI,    1, 14);
        op(REC,    2, 15);
        op(ABS,    3, 16);
        op(SATP,   1, 2, 17);
        op(SATN,   2, 1, 18);
        op(LAND,   5, 6, 19);
        op(LOR,    5, 6, 20);
        op(LXOR,   5, 6, 21);
        op(LNOT,   5, 22);
        op(POPCNT, 5, 23);
        op(BSEL,   5, 7, 24);

        // comparisons write the flag in dest, csel reads it from the last field: r1 if set, r2 if not
        op(BGT, 1, 2, 1);
        op(BLE, 2, 1, 2);
        op(BEQ, 1, 1, 3);
        op(BNE, 1, 2, 4);
        op(CSEL, 1, 2, 25, 1);
        op(CSEL, 1, 2, 26, 2);
        op(CSEL, 1, 2, 27, 3);
        op(CSEL, 1, 2, 28, 4);

        // flag logic: f6 = f1 and f2, f7 = not f1
        op(LFLAG, 1, 2, 6, 4'b1000);
        op(LFLAG, 1, 0, 7, 4'b0011);
        op(CSEL, 1, 2, 29, 6);
        op(CSEL, 1, 2, 30, 7);

        // bit 4 of r5 cleared from f7, which is not set
        op(BSET, 5, 7, 31, 7);

        word(STOP);
    end

    ////////////////////////////////////////
    //         RUN AND CHECK              //
    ////////////////////////////////////////

    integer errors = 0;

    task automatic check(input integer reg_n, input [31:0] expected, input string name);
        if(uut.registers.mem_a.ram[reg_n] !== expected) begin
            $display("RESULT ERROR: %s (r%0d) is 0x%08h, expected 0x%08h", name, reg_n, uut.registers.mem_a.ram[reg_n], expected);
            errors = errors + 1;
        end
    endtask

    initial begin
        axil_bfm = new(axi_master, 1);
        bfm_in = new(axi_programmer, 1);
        reset <= 0;
        run <= 0;
        #30 reset <= 1;
        #20;

        for(integer i = 0; i < prog_len; i++) #5 bfm_in.write(i*4, prog[i]);

        #40 run <= 1;
        #1 run <= 0;
        @(done);
        #100;

        check(10, $shortrealtobits(8.0),  "add");
        check(11, $shortrealtobits(4.0),  "sub");
        check(12, $shortrealtobits(12.0), "mul");
        check(13, $shortrealtobits(5.0),  "itf");
        check(14, 6,                      "fti");
        check(15, $shortrealtobits(0.5),  "rec");
        check(16, $shortrealtobits(3.0),  "abs");
        check(17, $shortrealtobits(2.0),  "satp");
        check(18, $shortrealtobits(6.0),  "satn");
        check(19, 32'h0000f000,           "and");
        check(20, 32'h0000fff0,           "or");
        check(21, 32'h00000ff0,           "xor");
        check(22, 32'hffff0f0f,           "not");
        check(23, 8,                      "popcnt");
        check(24, 1,                      "bsel");
        check(25, $shortrealtobits(6.0),  "bgt");
        check(26, $shortrealtobits(6.0),  "ble");
        check(27, $shortrealtobits(6.0),  "beq");
        check(28, $shortrealtobits(6.0),  "bne");
        check(29, $shortrealtobits(6.0),  "lflag and");
        check(30, $shortrealtobits(2.0),  "lflag not");
        check(31, 32'h0000f0e0,           "bset");

        if(errors == 0)
            $display("SIMULATION SUCCESSFUL");
        else
            $display("SIMULATION FAILED: %0d wrong results", errors);
        $finish;
    end

endmodule
