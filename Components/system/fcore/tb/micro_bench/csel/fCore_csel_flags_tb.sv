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
`include "axi_lite_BFM.svh"
`include "axi_full_bfm.svh"

// Targeted test of the flag based conditional select.
//
// The program is assembled by hand, as the toolchain does not emit the flag encoding yet. It runs on two channels, with
// opposite values of the input, so that it also shows that every channel has its own flags.
//
//   instruction layout: [4:0] opcode, [10:5] a, [16:11] b, [22:17] dest, [24:23] common io, [28:25] flag
//
//   r1  input (+1.0 on channel 0, -1.0 on channel 1)
//   r5  150.0, r6 200.0, r10 1.0
//   f1  r1 > 0, written by a comparison with the dest r10, which must not be touched
//   f3  r1 <= 0
//   r7  csel f1 ? r5 : r6        r8  csel f0 ? r5 : r6 (flag 0 reads as true)
//   r9  r1 > 0 in flag 0 mode, so the result goes to the register
//   r10 must still be 1.0
//   r11 csel f1 ? r5 : r6 again  r12 csel f3 ? r5 : r6 (the opposite of r7)
//   r5, r6 must be unchanged, the select has its own dest

module fCore_csel_flags_tb();

    localparam OP_NOP  = 0;
    localparam OP_LDC  = 6;
    localparam OP_BGT  = 8;
    localparam OP_BLE  = 9;
    localparam OP_STOP = 12;
    localparam OP_CSEL = 27;

    localparam REGISTERS_PER_CHANNEL = 64;
    localparam N_CHANNELS = 2;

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

    event core_loaded;

    fCore #(
        .FAST_DEBUG("TRUE"),
        .MAX_CHANNELS(4),
        .FULL_COMPARE(1),
        .CONDITIONAL_SELECT_IMPLEMENTED(1)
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


    //clock generation
    initial clock = 0;
    always #0.5 clock = ~clock;


    ////////////////////////////////////////
    //            PROGRAM                 //
    ////////////////////////////////////////

    reg [31:0] prog [255:0];
    integer prog_len = 0;

    function automatic [31:0] enc(input [4:0] op, input [5:0] a, input [5:0] b, input [5:0] d, input [3:0] flag);
        enc = {3'b0, flag, 2'b00, d, b, a, op};
    endfunction

    task automatic emit(input [31:0] word);
        prog[prog_len] = word;
        prog_len = prog_len + 1;
    endtask

    // the dependencies are spaced far wider than the latencies of the units, the test is not about them
    task automatic nops(input integer n);
        for(integer i = 0; i < n; i++) emit(enc(OP_NOP, 0, 0, 0, 0));
    endtask

    task automatic ldc(input [5:0] r, input [31:0] value);
        emit(enc(OP_LDC, r, 0, 0, 0));
        emit(value);
    endtask

    initial begin
        // the header the toolchain writes: metadata, io map and common io sections, each closed by a separator.
        // The istore counts the header words to find where the program starts, a missing separator
        // makes it take the program for the common io section, and the core then runs past the stop
        emit(32'hd0003);
        emit(32'hc);
        emit(32'h10002);
        emit(32'h30004);
        emit(32'hc);
        emit(32'hc);

        ldc(5,  $shortrealtobits(150.0));
        ldc(6,  $shortrealtobits(200.0));
        ldc(10, $shortrealtobits(1.0));
        nops(10);

        // flag 1 and 3 are set and not the registers: r10 is the dest of the first and must not change
        emit(enc(OP_BGT, 1, 0, 10, 1));
        emit(enc(OP_BLE, 1, 0, 0, 3));
        // flag 0: the result goes to the register
        emit(enc(OP_BGT, 1, 0, 9, 0));
        nops(10);

        emit(enc(OP_CSEL, 5, 6, 7, 1));
        emit(enc(OP_CSEL, 5, 6, 8, 0));
        emit(enc(OP_CSEL, 5, 6, 11, 1));
        emit(enc(OP_CSEL, 5, 6, 12, 3));
        nops(10);

        emit(enc(OP_STOP, 0, 0, 0, 0));
        nops(4);
    end


    ////////////////////////////////////////
    //             CHECKS                 //
    ////////////////////////////////////////

    integer errors = 0;

    // the registers are read from the register file, channel c starts at c*REGISTERS_PER_CHANNEL
    task automatic check(input integer channel, input integer reg_n, input [31:0] expected, input string name);
        reg [31:0] value;
        value = uut.registers.mem_a.ram[channel*REGISTERS_PER_CHANNEL + reg_n];
        if(value !== expected) begin
            $display("RESULT ERROR: channel %0d r%0d (%s) is 0x%08h, expected 0x%08h", channel, reg_n, name, value, expected);
            errors = errors + 1;
        end
    endtask

    task automatic check_channel(input integer channel, input real input_value);
        reg positive;
        reg [31:0] on_f1, on_f3;
        positive = input_value > 0;
        on_f1 = positive ? $shortrealtobits(150.0) : $shortrealtobits(200.0);
        on_f3 = positive ? $shortrealtobits(200.0) : $shortrealtobits(150.0);

        check(channel, 7,  on_f1, "csel on flag 1");
        check(channel, 8,  $shortrealtobits(150.0), "csel on flag 0 is unconditional");
        check(channel, 9,  positive ? 32'hffffffff : 32'h0, "comparison to flag 0 writes the register");
        check(channel, 10, $shortrealtobits(1.0), "comparison to a flag does not write its dest");
        check(channel, 11, on_f1, "second csel on flag 1");
        check(channel, 12, on_f3, "csel on flag 3");
        check(channel, 5,  $shortrealtobits(150.0), "csel does not overwrite operand a");
        check(channel, 6,  $shortrealtobits(200.0), "csel does not overwrite operand b");
    endtask


    ////////////////////////////////////////
    //            SEQUENCE                //
    ////////////////////////////////////////

    // reset generation
    initial begin
        axil_bfm = new(axi_master,1);
        bfm_in = new(axi_programmer, 1);
        reset <=0;
        run <= 0;
        #10.5;
        #20.5 reset <=1;
        #40;
        @(core_loaded);
        // n_channels in the low half. The inputs are written raw, the address is the register address of the channel
        #35 axil_bfm.write(32'h43c00000, N_CHANNELS);
        #35 axil_bfm.write(32'h43c00000 + 4*(0*REGISTERS_PER_CHANNEL + 1), $shortrealtobits(1.0));
        #35 axil_bfm.write(32'h43c00000 + 4*(1*REGISTERS_PER_CHANNEL + 1), $shortrealtobits(-1.0));
        #4 run <= 1;
        #1 run <=  0;
        @(done);
        #100;

        check_channel(0, 1.0);
        check_channel(1, -1.0);

        if(errors == 0)
            $display ("SIMULATION SUCCESSFUL");
        else
            $display ("SIMULATION FAILED: %0d wrong registers", errors);
        $finish;
    end


    initial begin
        #50.5;
        // the program is built in the initial block above, at time 0
        for(integer i = 0; i < prog_len; i++)begin
            #5 bfm_in.write(i*4, prog[i]);
        end
        ->core_loaded;
    end

endmodule
