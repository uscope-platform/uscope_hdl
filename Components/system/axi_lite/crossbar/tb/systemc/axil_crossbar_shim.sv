//  Copyright 2026 University of Nottingham
//  Author: Filippo Savi <filssavi@gmail.com>
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.

`timescale 10ns / 1ns

// axil_crossbar_interface with plain ports instead of interfaces: Verilator can not have interface ports on the top
// level module, so this is what the SystemC testbench is connected to. One master, axil_in0, and 8 slaves, axil_out<n>.
// The slave n is at the address n << 28 and decodes the 4 bits above it, so every address from 0x80000000 up is not a
// slave. The number of slaves is the default one of the crossbar: Verilator sizes the address arrays of the parameters
// with the default value and not with the one given, so another number is not accepted. The ports are the signals of
// the interfaces in lower case after the name of the interface, which is what sctb::axil_driver and
// sctb::axil_responder connect
module axil_crossbar_shim (
    input wire clock,
    input wire reset,
    input wire [31:0] axil_in0_awaddr,
    input wire [2:0] axil_in0_awprot,
    input wire axil_in0_awvalid,
    output wire axil_in0_awready,
    input wire [31:0] axil_in0_wdata,
    input wire [3:0] axil_in0_wstrb,
    input wire axil_in0_wvalid,
    output wire axil_in0_wready,
    output wire [1:0] axil_in0_bresp,
    output wire axil_in0_bvalid,
    input wire axil_in0_bready,
    input wire [31:0] axil_in0_araddr,
    input wire [2:0] axil_in0_arprot,
    input wire axil_in0_arvalid,
    output wire axil_in0_arready,
    output wire [31:0] axil_in0_rdata,
    output wire [1:0] axil_in0_rresp,
    output wire axil_in0_rvalid,
    input wire axil_in0_rready,
    output wire [31:0] axil_out0_awaddr,
    output wire [2:0] axil_out0_awprot,
    output wire axil_out0_awvalid,
    input wire axil_out0_awready,
    output wire [31:0] axil_out0_wdata,
    output wire [3:0] axil_out0_wstrb,
    output wire axil_out0_wvalid,
    input wire axil_out0_wready,
    input wire [1:0] axil_out0_bresp,
    input wire axil_out0_bvalid,
    output wire axil_out0_bready,
    output wire [31:0] axil_out0_araddr,
    output wire [2:0] axil_out0_arprot,
    output wire axil_out0_arvalid,
    input wire axil_out0_arready,
    input wire [31:0] axil_out0_rdata,
    input wire [1:0] axil_out0_rresp,
    input wire axil_out0_rvalid,
    output wire axil_out0_rready,
    output wire [31:0] axil_out1_awaddr,
    output wire [2:0] axil_out1_awprot,
    output wire axil_out1_awvalid,
    input wire axil_out1_awready,
    output wire [31:0] axil_out1_wdata,
    output wire [3:0] axil_out1_wstrb,
    output wire axil_out1_wvalid,
    input wire axil_out1_wready,
    input wire [1:0] axil_out1_bresp,
    input wire axil_out1_bvalid,
    output wire axil_out1_bready,
    output wire [31:0] axil_out1_araddr,
    output wire [2:0] axil_out1_arprot,
    output wire axil_out1_arvalid,
    input wire axil_out1_arready,
    input wire [31:0] axil_out1_rdata,
    input wire [1:0] axil_out1_rresp,
    input wire axil_out1_rvalid,
    output wire axil_out1_rready,
    output wire [31:0] axil_out2_awaddr,
    output wire [2:0] axil_out2_awprot,
    output wire axil_out2_awvalid,
    input wire axil_out2_awready,
    output wire [31:0] axil_out2_wdata,
    output wire [3:0] axil_out2_wstrb,
    output wire axil_out2_wvalid,
    input wire axil_out2_wready,
    input wire [1:0] axil_out2_bresp,
    input wire axil_out2_bvalid,
    output wire axil_out2_bready,
    output wire [31:0] axil_out2_araddr,
    output wire [2:0] axil_out2_arprot,
    output wire axil_out2_arvalid,
    input wire axil_out2_arready,
    input wire [31:0] axil_out2_rdata,
    input wire [1:0] axil_out2_rresp,
    input wire axil_out2_rvalid,
    output wire axil_out2_rready,
    output wire [31:0] axil_out3_awaddr,
    output wire [2:0] axil_out3_awprot,
    output wire axil_out3_awvalid,
    input wire axil_out3_awready,
    output wire [31:0] axil_out3_wdata,
    output wire [3:0] axil_out3_wstrb,
    output wire axil_out3_wvalid,
    input wire axil_out3_wready,
    input wire [1:0] axil_out3_bresp,
    input wire axil_out3_bvalid,
    output wire axil_out3_bready,
    output wire [31:0] axil_out3_araddr,
    output wire [2:0] axil_out3_arprot,
    output wire axil_out3_arvalid,
    input wire axil_out3_arready,
    input wire [31:0] axil_out3_rdata,
    input wire [1:0] axil_out3_rresp,
    input wire axil_out3_rvalid,
    output wire axil_out3_rready,
    output wire [31:0] axil_out4_awaddr,
    output wire [2:0] axil_out4_awprot,
    output wire axil_out4_awvalid,
    input wire axil_out4_awready,
    output wire [31:0] axil_out4_wdata,
    output wire [3:0] axil_out4_wstrb,
    output wire axil_out4_wvalid,
    input wire axil_out4_wready,
    input wire [1:0] axil_out4_bresp,
    input wire axil_out4_bvalid,
    output wire axil_out4_bready,
    output wire [31:0] axil_out4_araddr,
    output wire [2:0] axil_out4_arprot,
    output wire axil_out4_arvalid,
    input wire axil_out4_arready,
    input wire [31:0] axil_out4_rdata,
    input wire [1:0] axil_out4_rresp,
    input wire axil_out4_rvalid,
    output wire axil_out4_rready,
    output wire [31:0] axil_out5_awaddr,
    output wire [2:0] axil_out5_awprot,
    output wire axil_out5_awvalid,
    input wire axil_out5_awready,
    output wire [31:0] axil_out5_wdata,
    output wire [3:0] axil_out5_wstrb,
    output wire axil_out5_wvalid,
    input wire axil_out5_wready,
    input wire [1:0] axil_out5_bresp,
    input wire axil_out5_bvalid,
    output wire axil_out5_bready,
    output wire [31:0] axil_out5_araddr,
    output wire [2:0] axil_out5_arprot,
    output wire axil_out5_arvalid,
    input wire axil_out5_arready,
    input wire [31:0] axil_out5_rdata,
    input wire [1:0] axil_out5_rresp,
    input wire axil_out5_rvalid,
    output wire axil_out5_rready,
    output wire [31:0] axil_out6_awaddr,
    output wire [2:0] axil_out6_awprot,
    output wire axil_out6_awvalid,
    input wire axil_out6_awready,
    output wire [31:0] axil_out6_wdata,
    output wire [3:0] axil_out6_wstrb,
    output wire axil_out6_wvalid,
    input wire axil_out6_wready,
    input wire [1:0] axil_out6_bresp,
    input wire axil_out6_bvalid,
    output wire axil_out6_bready,
    output wire [31:0] axil_out6_araddr,
    output wire [2:0] axil_out6_arprot,
    output wire axil_out6_arvalid,
    input wire axil_out6_arready,
    input wire [31:0] axil_out6_rdata,
    input wire [1:0] axil_out6_rresp,
    input wire axil_out6_rvalid,
    output wire axil_out6_rready,
    output wire [31:0] axil_out7_awaddr,
    output wire [2:0] axil_out7_awprot,
    output wire axil_out7_awvalid,
    input wire axil_out7_awready,
    output wire [31:0] axil_out7_wdata,
    output wire [3:0] axil_out7_wstrb,
    output wire axil_out7_wvalid,
    input wire axil_out7_wready,
    input wire [1:0] axil_out7_bresp,
    input wire axil_out7_bvalid,
    output wire axil_out7_bready,
    output wire [31:0] axil_out7_araddr,
    output wire [2:0] axil_out7_arprot,
    output wire axil_out7_arvalid,
    input wire axil_out7_arready,
    input wire [31:0] axil_out7_rdata,
    input wire [1:0] axil_out7_rresp,
    input wire axil_out7_rvalid,
    output wire axil_out7_rready
);
    localparam NM = 1;
    localparam NS = 8;

    axi_lite ins [NM-1:0] ();
    axi_lite outs [NS-1:0] ();

    axil_crossbar_interface #(
        .NM(NM),
        .NS(NS),
        .SLAVE_ADDR('{32'h70000000, 32'h60000000, 32'h50000000, 32'h40000000, 32'h30000000, 32'h20000000, 32'h10000000, 32'h00000000}),
        .SLAVE_MASK('{32'hF0000000, 32'hF0000000, 32'hF0000000, 32'hF0000000, 32'hF0000000, 32'hF0000000, 32'hF0000000, 32'hF0000000})
    ) dut (
        .clock(clock),
        .reset(reset),
        .slaves(ins),
        .masters(outs)
    );

    assign ins[0].AWADDR = axil_in0_awaddr;  assign ins[0].AWPROT = axil_in0_awprot;  assign ins[0].AWVALID = axil_in0_awvalid;  assign axil_in0_awready = ins[0].AWREADY;
    assign ins[0].WDATA = axil_in0_wdata;  assign ins[0].WSTRB = axil_in0_wstrb;  assign ins[0].WVALID = axil_in0_wvalid;  assign axil_in0_wready = ins[0].WREADY;
    assign axil_in0_bresp = ins[0].BRESP;  assign axil_in0_bvalid = ins[0].BVALID;  assign ins[0].BREADY = axil_in0_bready;
    assign ins[0].ARADDR = axil_in0_araddr;  assign ins[0].ARPROT = axil_in0_arprot;  assign ins[0].ARVALID = axil_in0_arvalid;  assign axil_in0_arready = ins[0].ARREADY;
    assign axil_in0_rdata = ins[0].RDATA;  assign axil_in0_rresp = ins[0].RRESP;  assign axil_in0_rvalid = ins[0].RVALID;  assign ins[0].RREADY = axil_in0_rready;

    assign axil_out0_awaddr = outs[0].AWADDR;  assign axil_out0_awprot = 3'b0;  assign axil_out0_awvalid = outs[0].AWVALID;  assign outs[0].AWREADY = axil_out0_awready;
    assign axil_out0_wdata = outs[0].WDATA;  assign axil_out0_wstrb = outs[0].WSTRB;  assign axil_out0_wvalid = outs[0].WVALID;  assign outs[0].WREADY = axil_out0_wready;
    assign outs[0].BRESP = axil_out0_bresp;  assign outs[0].BVALID = axil_out0_bvalid;  assign axil_out0_bready = outs[0].BREADY;
    assign axil_out0_araddr = outs[0].ARADDR;  assign axil_out0_arprot = 3'b0;  assign axil_out0_arvalid = outs[0].ARVALID;  assign outs[0].ARREADY = axil_out0_arready;
    assign outs[0].RDATA = axil_out0_rdata;  assign outs[0].RRESP = axil_out0_rresp;  assign outs[0].RVALID = axil_out0_rvalid;  assign axil_out0_rready = outs[0].RREADY;

    assign axil_out1_awaddr = outs[1].AWADDR;  assign axil_out1_awprot = 3'b0;  assign axil_out1_awvalid = outs[1].AWVALID;  assign outs[1].AWREADY = axil_out1_awready;
    assign axil_out1_wdata = outs[1].WDATA;  assign axil_out1_wstrb = outs[1].WSTRB;  assign axil_out1_wvalid = outs[1].WVALID;  assign outs[1].WREADY = axil_out1_wready;
    assign outs[1].BRESP = axil_out1_bresp;  assign outs[1].BVALID = axil_out1_bvalid;  assign axil_out1_bready = outs[1].BREADY;
    assign axil_out1_araddr = outs[1].ARADDR;  assign axil_out1_arprot = 3'b0;  assign axil_out1_arvalid = outs[1].ARVALID;  assign outs[1].ARREADY = axil_out1_arready;
    assign outs[1].RDATA = axil_out1_rdata;  assign outs[1].RRESP = axil_out1_rresp;  assign outs[1].RVALID = axil_out1_rvalid;  assign axil_out1_rready = outs[1].RREADY;

    assign axil_out2_awaddr = outs[2].AWADDR;  assign axil_out2_awprot = 3'b0;  assign axil_out2_awvalid = outs[2].AWVALID;  assign outs[2].AWREADY = axil_out2_awready;
    assign axil_out2_wdata = outs[2].WDATA;  assign axil_out2_wstrb = outs[2].WSTRB;  assign axil_out2_wvalid = outs[2].WVALID;  assign outs[2].WREADY = axil_out2_wready;
    assign outs[2].BRESP = axil_out2_bresp;  assign outs[2].BVALID = axil_out2_bvalid;  assign axil_out2_bready = outs[2].BREADY;
    assign axil_out2_araddr = outs[2].ARADDR;  assign axil_out2_arprot = 3'b0;  assign axil_out2_arvalid = outs[2].ARVALID;  assign outs[2].ARREADY = axil_out2_arready;
    assign outs[2].RDATA = axil_out2_rdata;  assign outs[2].RRESP = axil_out2_rresp;  assign outs[2].RVALID = axil_out2_rvalid;  assign axil_out2_rready = outs[2].RREADY;

    assign axil_out3_awaddr = outs[3].AWADDR;  assign axil_out3_awprot = 3'b0;  assign axil_out3_awvalid = outs[3].AWVALID;  assign outs[3].AWREADY = axil_out3_awready;
    assign axil_out3_wdata = outs[3].WDATA;  assign axil_out3_wstrb = outs[3].WSTRB;  assign axil_out3_wvalid = outs[3].WVALID;  assign outs[3].WREADY = axil_out3_wready;
    assign outs[3].BRESP = axil_out3_bresp;  assign outs[3].BVALID = axil_out3_bvalid;  assign axil_out3_bready = outs[3].BREADY;
    assign axil_out3_araddr = outs[3].ARADDR;  assign axil_out3_arprot = 3'b0;  assign axil_out3_arvalid = outs[3].ARVALID;  assign outs[3].ARREADY = axil_out3_arready;
    assign outs[3].RDATA = axil_out3_rdata;  assign outs[3].RRESP = axil_out3_rresp;  assign outs[3].RVALID = axil_out3_rvalid;  assign axil_out3_rready = outs[3].RREADY;

    assign axil_out4_awaddr = outs[4].AWADDR;  assign axil_out4_awprot = 3'b0;  assign axil_out4_awvalid = outs[4].AWVALID;  assign outs[4].AWREADY = axil_out4_awready;
    assign axil_out4_wdata = outs[4].WDATA;  assign axil_out4_wstrb = outs[4].WSTRB;  assign axil_out4_wvalid = outs[4].WVALID;  assign outs[4].WREADY = axil_out4_wready;
    assign outs[4].BRESP = axil_out4_bresp;  assign outs[4].BVALID = axil_out4_bvalid;  assign axil_out4_bready = outs[4].BREADY;
    assign axil_out4_araddr = outs[4].ARADDR;  assign axil_out4_arprot = 3'b0;  assign axil_out4_arvalid = outs[4].ARVALID;  assign outs[4].ARREADY = axil_out4_arready;
    assign outs[4].RDATA = axil_out4_rdata;  assign outs[4].RRESP = axil_out4_rresp;  assign outs[4].RVALID = axil_out4_rvalid;  assign axil_out4_rready = outs[4].RREADY;

    assign axil_out5_awaddr = outs[5].AWADDR;  assign axil_out5_awprot = 3'b0;  assign axil_out5_awvalid = outs[5].AWVALID;  assign outs[5].AWREADY = axil_out5_awready;
    assign axil_out5_wdata = outs[5].WDATA;  assign axil_out5_wstrb = outs[5].WSTRB;  assign axil_out5_wvalid = outs[5].WVALID;  assign outs[5].WREADY = axil_out5_wready;
    assign outs[5].BRESP = axil_out5_bresp;  assign outs[5].BVALID = axil_out5_bvalid;  assign axil_out5_bready = outs[5].BREADY;
    assign axil_out5_araddr = outs[5].ARADDR;  assign axil_out5_arprot = 3'b0;  assign axil_out5_arvalid = outs[5].ARVALID;  assign outs[5].ARREADY = axil_out5_arready;
    assign outs[5].RDATA = axil_out5_rdata;  assign outs[5].RRESP = axil_out5_rresp;  assign outs[5].RVALID = axil_out5_rvalid;  assign axil_out5_rready = outs[5].RREADY;

    assign axil_out6_awaddr = outs[6].AWADDR;  assign axil_out6_awprot = 3'b0;  assign axil_out6_awvalid = outs[6].AWVALID;  assign outs[6].AWREADY = axil_out6_awready;
    assign axil_out6_wdata = outs[6].WDATA;  assign axil_out6_wstrb = outs[6].WSTRB;  assign axil_out6_wvalid = outs[6].WVALID;  assign outs[6].WREADY = axil_out6_wready;
    assign outs[6].BRESP = axil_out6_bresp;  assign outs[6].BVALID = axil_out6_bvalid;  assign axil_out6_bready = outs[6].BREADY;
    assign axil_out6_araddr = outs[6].ARADDR;  assign axil_out6_arprot = 3'b0;  assign axil_out6_arvalid = outs[6].ARVALID;  assign outs[6].ARREADY = axil_out6_arready;
    assign outs[6].RDATA = axil_out6_rdata;  assign outs[6].RRESP = axil_out6_rresp;  assign outs[6].RVALID = axil_out6_rvalid;  assign axil_out6_rready = outs[6].RREADY;

    assign axil_out7_awaddr = outs[7].AWADDR;  assign axil_out7_awprot = 3'b0;  assign axil_out7_awvalid = outs[7].AWVALID;  assign outs[7].AWREADY = axil_out7_awready;
    assign axil_out7_wdata = outs[7].WDATA;  assign axil_out7_wstrb = outs[7].WSTRB;  assign axil_out7_wvalid = outs[7].WVALID;  assign outs[7].WREADY = axil_out7_wready;
    assign outs[7].BRESP = axil_out7_bresp;  assign outs[7].BVALID = axil_out7_bvalid;  assign axil_out7_bready = outs[7].BREADY;
    assign axil_out7_araddr = outs[7].ARADDR;  assign axil_out7_arprot = 3'b0;  assign axil_out7_arvalid = outs[7].ARVALID;  assign outs[7].ARREADY = axil_out7_arready;
    assign outs[7].RDATA = axil_out7_rdata;  assign outs[7].RRESP = axil_out7_rresp;  assign outs[7].RVALID = axil_out7_rvalid;  assign axil_out7_rready = outs[7].RREADY;
endmodule
