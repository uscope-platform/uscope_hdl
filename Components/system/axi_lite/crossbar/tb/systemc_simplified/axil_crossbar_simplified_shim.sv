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

// axil_crossbar_simplified with plain ports instead of interfaces: Verilator can not have interface ports on the top
// level module, so this is what the SystemC testbench is connected to. One master, axil_in0, and 8 slaves, axil_out<n>.
// The slave n is at the address n << 28 and decodes the 4 bits above it, so every address from 0x80000000 up is not a
// slave. The number of slaves is the default one of the crossbar: Verilator sizes the address map array of the
// parameters with the default value and not with the one given, so another number is not accepted.
//
// The odd slaves take the write address only once the write data is there too, as the Xilinx AXI lite peripheral
// template does. axil_address_waits_for_data sits between the crossbar and every slave and does that for the odd ones,
// the even ones take the two in any order as sctb::axil_slave does.
//
// REGISTERED is passed to the crossbar, the CMake project builds the test once for each of its values
module axil_crossbar_simplified_shim #(
    parameter string REGISTERED = "NONE"
) (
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
    localparam NS = 8;

    axi_lite master_bus ();
    axi_lite crossbar_side [NS-1:0] ();
    axi_lite testbench_side [NS-1:0] ();

    axil_crossbar_simplified #(
        .OUTPUTS(NS),
        .REGISTERED(REGISTERED),
        .SLAVES('{
            '{base: 'h0000_0000, mask: 'hF000_0000},
            '{base: 'h1000_0000, mask: 'hF000_0000},
            '{base: 'h2000_0000, mask: 'hF000_0000},
            '{base: 'h3000_0000, mask: 'hF000_0000},
            '{base: 'h4000_0000, mask: 'hF000_0000},
            '{base: 'h5000_0000, mask: 'hF000_0000},
            '{base: 'h6000_0000, mask: 'hF000_0000},
            '{base: 'h7000_0000, mask: 'hF000_0000}
        })
    ) dut (
        .clock(clock),
        .reset(reset),
        .axi_in(master_bus),
        .axi_out(crossbar_side)
    );

    for(genvar i = 0; i < NS; i++) begin : slave_behaviour
        axil_address_waits_for_data #(
            .ENABLED(i % 2)
        ) gate (
            .clock(clock),
            .reset(reset),
            .crossbar(crossbar_side[i]),
            .slave(testbench_side[i])
        );
    end

    assign master_bus.AWADDR = axil_in0_awaddr;
    assign master_bus.AWPROT = axil_in0_awprot;
    assign master_bus.AWVALID = axil_in0_awvalid;
    assign axil_in0_awready = master_bus.AWREADY;
    assign master_bus.WDATA = axil_in0_wdata;
    assign master_bus.WSTRB = axil_in0_wstrb;
    assign master_bus.WVALID = axil_in0_wvalid;
    assign axil_in0_wready = master_bus.WREADY;
    assign axil_in0_bresp = master_bus.BRESP;
    assign axil_in0_bvalid = master_bus.BVALID;
    assign master_bus.BREADY = axil_in0_bready;
    assign master_bus.ARADDR = axil_in0_araddr;
    assign master_bus.ARPROT = axil_in0_arprot;
    assign master_bus.ARVALID = axil_in0_arvalid;
    assign axil_in0_arready = master_bus.ARREADY;
    assign axil_in0_rdata = master_bus.RDATA;
    assign axil_in0_rresp = master_bus.RRESP;
    assign axil_in0_rvalid = master_bus.RVALID;
    assign master_bus.RREADY = axil_in0_rready;

    assign axil_out0_awaddr = testbench_side[0].AWADDR;
    assign axil_out0_awprot = testbench_side[0].AWPROT;
    assign axil_out0_awvalid = testbench_side[0].AWVALID;
    assign testbench_side[0].AWREADY = axil_out0_awready;
    assign axil_out0_wdata = testbench_side[0].WDATA;
    assign axil_out0_wstrb = testbench_side[0].WSTRB;
    assign axil_out0_wvalid = testbench_side[0].WVALID;
    assign testbench_side[0].WREADY = axil_out0_wready;
    assign testbench_side[0].BRESP = axil_out0_bresp;
    assign testbench_side[0].BVALID = axil_out0_bvalid;
    assign axil_out0_bready = testbench_side[0].BREADY;
    assign axil_out0_araddr = testbench_side[0].ARADDR;
    assign axil_out0_arprot = testbench_side[0].ARPROT;
    assign axil_out0_arvalid = testbench_side[0].ARVALID;
    assign testbench_side[0].ARREADY = axil_out0_arready;
    assign testbench_side[0].RDATA = axil_out0_rdata;
    assign testbench_side[0].RRESP = axil_out0_rresp;
    assign testbench_side[0].RVALID = axil_out0_rvalid;
    assign axil_out0_rready = testbench_side[0].RREADY;

    assign axil_out1_awaddr = testbench_side[1].AWADDR;
    assign axil_out1_awprot = testbench_side[1].AWPROT;
    assign axil_out1_awvalid = testbench_side[1].AWVALID;
    assign testbench_side[1].AWREADY = axil_out1_awready;
    assign axil_out1_wdata = testbench_side[1].WDATA;
    assign axil_out1_wstrb = testbench_side[1].WSTRB;
    assign axil_out1_wvalid = testbench_side[1].WVALID;
    assign testbench_side[1].WREADY = axil_out1_wready;
    assign testbench_side[1].BRESP = axil_out1_bresp;
    assign testbench_side[1].BVALID = axil_out1_bvalid;
    assign axil_out1_bready = testbench_side[1].BREADY;
    assign axil_out1_araddr = testbench_side[1].ARADDR;
    assign axil_out1_arprot = testbench_side[1].ARPROT;
    assign axil_out1_arvalid = testbench_side[1].ARVALID;
    assign testbench_side[1].ARREADY = axil_out1_arready;
    assign testbench_side[1].RDATA = axil_out1_rdata;
    assign testbench_side[1].RRESP = axil_out1_rresp;
    assign testbench_side[1].RVALID = axil_out1_rvalid;
    assign axil_out1_rready = testbench_side[1].RREADY;

    assign axil_out2_awaddr = testbench_side[2].AWADDR;
    assign axil_out2_awprot = testbench_side[2].AWPROT;
    assign axil_out2_awvalid = testbench_side[2].AWVALID;
    assign testbench_side[2].AWREADY = axil_out2_awready;
    assign axil_out2_wdata = testbench_side[2].WDATA;
    assign axil_out2_wstrb = testbench_side[2].WSTRB;
    assign axil_out2_wvalid = testbench_side[2].WVALID;
    assign testbench_side[2].WREADY = axil_out2_wready;
    assign testbench_side[2].BRESP = axil_out2_bresp;
    assign testbench_side[2].BVALID = axil_out2_bvalid;
    assign axil_out2_bready = testbench_side[2].BREADY;
    assign axil_out2_araddr = testbench_side[2].ARADDR;
    assign axil_out2_arprot = testbench_side[2].ARPROT;
    assign axil_out2_arvalid = testbench_side[2].ARVALID;
    assign testbench_side[2].ARREADY = axil_out2_arready;
    assign testbench_side[2].RDATA = axil_out2_rdata;
    assign testbench_side[2].RRESP = axil_out2_rresp;
    assign testbench_side[2].RVALID = axil_out2_rvalid;
    assign axil_out2_rready = testbench_side[2].RREADY;

    assign axil_out3_awaddr = testbench_side[3].AWADDR;
    assign axil_out3_awprot = testbench_side[3].AWPROT;
    assign axil_out3_awvalid = testbench_side[3].AWVALID;
    assign testbench_side[3].AWREADY = axil_out3_awready;
    assign axil_out3_wdata = testbench_side[3].WDATA;
    assign axil_out3_wstrb = testbench_side[3].WSTRB;
    assign axil_out3_wvalid = testbench_side[3].WVALID;
    assign testbench_side[3].WREADY = axil_out3_wready;
    assign testbench_side[3].BRESP = axil_out3_bresp;
    assign testbench_side[3].BVALID = axil_out3_bvalid;
    assign axil_out3_bready = testbench_side[3].BREADY;
    assign axil_out3_araddr = testbench_side[3].ARADDR;
    assign axil_out3_arprot = testbench_side[3].ARPROT;
    assign axil_out3_arvalid = testbench_side[3].ARVALID;
    assign testbench_side[3].ARREADY = axil_out3_arready;
    assign testbench_side[3].RDATA = axil_out3_rdata;
    assign testbench_side[3].RRESP = axil_out3_rresp;
    assign testbench_side[3].RVALID = axil_out3_rvalid;
    assign axil_out3_rready = testbench_side[3].RREADY;

    assign axil_out4_awaddr = testbench_side[4].AWADDR;
    assign axil_out4_awprot = testbench_side[4].AWPROT;
    assign axil_out4_awvalid = testbench_side[4].AWVALID;
    assign testbench_side[4].AWREADY = axil_out4_awready;
    assign axil_out4_wdata = testbench_side[4].WDATA;
    assign axil_out4_wstrb = testbench_side[4].WSTRB;
    assign axil_out4_wvalid = testbench_side[4].WVALID;
    assign testbench_side[4].WREADY = axil_out4_wready;
    assign testbench_side[4].BRESP = axil_out4_bresp;
    assign testbench_side[4].BVALID = axil_out4_bvalid;
    assign axil_out4_bready = testbench_side[4].BREADY;
    assign axil_out4_araddr = testbench_side[4].ARADDR;
    assign axil_out4_arprot = testbench_side[4].ARPROT;
    assign axil_out4_arvalid = testbench_side[4].ARVALID;
    assign testbench_side[4].ARREADY = axil_out4_arready;
    assign testbench_side[4].RDATA = axil_out4_rdata;
    assign testbench_side[4].RRESP = axil_out4_rresp;
    assign testbench_side[4].RVALID = axil_out4_rvalid;
    assign axil_out4_rready = testbench_side[4].RREADY;

    assign axil_out5_awaddr = testbench_side[5].AWADDR;
    assign axil_out5_awprot = testbench_side[5].AWPROT;
    assign axil_out5_awvalid = testbench_side[5].AWVALID;
    assign testbench_side[5].AWREADY = axil_out5_awready;
    assign axil_out5_wdata = testbench_side[5].WDATA;
    assign axil_out5_wstrb = testbench_side[5].WSTRB;
    assign axil_out5_wvalid = testbench_side[5].WVALID;
    assign testbench_side[5].WREADY = axil_out5_wready;
    assign testbench_side[5].BRESP = axil_out5_bresp;
    assign testbench_side[5].BVALID = axil_out5_bvalid;
    assign axil_out5_bready = testbench_side[5].BREADY;
    assign axil_out5_araddr = testbench_side[5].ARADDR;
    assign axil_out5_arprot = testbench_side[5].ARPROT;
    assign axil_out5_arvalid = testbench_side[5].ARVALID;
    assign testbench_side[5].ARREADY = axil_out5_arready;
    assign testbench_side[5].RDATA = axil_out5_rdata;
    assign testbench_side[5].RRESP = axil_out5_rresp;
    assign testbench_side[5].RVALID = axil_out5_rvalid;
    assign axil_out5_rready = testbench_side[5].RREADY;

    assign axil_out6_awaddr = testbench_side[6].AWADDR;
    assign axil_out6_awprot = testbench_side[6].AWPROT;
    assign axil_out6_awvalid = testbench_side[6].AWVALID;
    assign testbench_side[6].AWREADY = axil_out6_awready;
    assign axil_out6_wdata = testbench_side[6].WDATA;
    assign axil_out6_wstrb = testbench_side[6].WSTRB;
    assign axil_out6_wvalid = testbench_side[6].WVALID;
    assign testbench_side[6].WREADY = axil_out6_wready;
    assign testbench_side[6].BRESP = axil_out6_bresp;
    assign testbench_side[6].BVALID = axil_out6_bvalid;
    assign axil_out6_bready = testbench_side[6].BREADY;
    assign axil_out6_araddr = testbench_side[6].ARADDR;
    assign axil_out6_arprot = testbench_side[6].ARPROT;
    assign axil_out6_arvalid = testbench_side[6].ARVALID;
    assign testbench_side[6].ARREADY = axil_out6_arready;
    assign testbench_side[6].RDATA = axil_out6_rdata;
    assign testbench_side[6].RRESP = axil_out6_rresp;
    assign testbench_side[6].RVALID = axil_out6_rvalid;
    assign axil_out6_rready = testbench_side[6].RREADY;

    assign axil_out7_awaddr = testbench_side[7].AWADDR;
    assign axil_out7_awprot = testbench_side[7].AWPROT;
    assign axil_out7_awvalid = testbench_side[7].AWVALID;
    assign testbench_side[7].AWREADY = axil_out7_awready;
    assign axil_out7_wdata = testbench_side[7].WDATA;
    assign axil_out7_wstrb = testbench_side[7].WSTRB;
    assign axil_out7_wvalid = testbench_side[7].WVALID;
    assign testbench_side[7].WREADY = axil_out7_wready;
    assign testbench_side[7].BRESP = axil_out7_bresp;
    assign testbench_side[7].BVALID = axil_out7_bvalid;
    assign axil_out7_bready = testbench_side[7].BREADY;
    assign axil_out7_araddr = testbench_side[7].ARADDR;
    assign axil_out7_arprot = testbench_side[7].ARPROT;
    assign axil_out7_arvalid = testbench_side[7].ARVALID;
    assign testbench_side[7].ARREADY = axil_out7_arready;
    assign testbench_side[7].RDATA = axil_out7_rdata;
    assign testbench_side[7].RRESP = axil_out7_rresp;
    assign testbench_side[7].RVALID = axil_out7_rvalid;
    assign axil_out7_rready = testbench_side[7].RREADY;

endmodule


// Between the crossbar and a slave. When ENABLED the slave is only offered the write address while the write data is
// offered too, or has already been taken, so the address can not be taken before the data is there. Everything else
// goes straight through
module axil_address_waits_for_data #(
    parameter ENABLED = 1
) (
    input wire clock,
    input wire reset,
    axi_lite.slave crossbar,
    axi_lite.master slave
);

    reg data_taken;

    always_ff @(posedge clock) begin
        if(!reset) begin
            data_taken <= 0;
        end else begin
            if(crossbar.WVALID && crossbar.WREADY) data_taken <= 1;
            if(crossbar.BVALID && crossbar.BREADY) data_taken <= 0;
        end
    end

    wire address_allowed = !ENABLED || crossbar.WVALID || data_taken;

    assign slave.AWADDR = crossbar.AWADDR;
    assign slave.AWPROT = crossbar.AWPROT;
    assign slave.AWVALID = crossbar.AWVALID && address_allowed;
    assign crossbar.AWREADY = slave.AWREADY && address_allowed;

    assign slave.WDATA = crossbar.WDATA;
    assign slave.WSTRB = crossbar.WSTRB;
    assign slave.WVALID = crossbar.WVALID;
    assign crossbar.WREADY = slave.WREADY;

    assign crossbar.BRESP = slave.BRESP;
    assign crossbar.BVALID = slave.BVALID;
    assign slave.BREADY = crossbar.BREADY;

    assign slave.ARADDR = crossbar.ARADDR;
    assign slave.ARPROT = crossbar.ARPROT;
    assign slave.ARVALID = crossbar.ARVALID;
    assign crossbar.ARREADY = slave.ARREADY;

    assign crossbar.RDATA = slave.RDATA;
    assign crossbar.RRESP = slave.RRESP;
    assign crossbar.RVALID = slave.RVALID;
    assign slave.RREADY = crossbar.RREADY;

    assign slave.BASE_ADDRESS = crossbar.BASE_ADDRESS;

endmodule
