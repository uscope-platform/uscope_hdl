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

// fCore with plain ports instead of interfaces: Verilator can not have interface ports on the top level module, so this
// is what the SystemC testbench is connected to. The axi port, which loads the program and reads the registers back
// through the debug interface, is axi_* as sctb::axi_driver connects it, the control registers, where the number of
// channels is, are control_*, and the DMA write stream, which the common io is written through, is common_*. The other
// DMA streams and the EFI streams are not used yet and are tied off. Every unit the fuzzer of the toolchain makes
// instructions for is in the core. The results the core writes to its register file are writeback_*, the ones it writes to
// its flags are flag_*, and the opcode the decoder registers for the ALU is exec_opcode, for the testbench to follow
module fcore_fuzz_shim (
    input wire clock,
    input wire reset,
    input wire run,
    output wire done,
    output wire fault,
    output wire writeback_valid,
    output wire [31:0] writeback_dest,
    output wire [31:0] writeback_data,
    output wire flag_valid,
    output wire [31:0] flag_dest,
    output wire [31:0] flag_data,
    output wire [4:0] exec_opcode,
    input wire common_valid,
    input wire [31:0] common_address,
    input wire [31:0] common_data,
    input wire axi_awid,
    input wire [31:0] axi_awaddr,
    input wire [7:0] axi_awlen,
    input wire [2:0] axi_awsize,
    input wire [1:0] axi_awburst,
    input wire axi_awlock,
    input wire [3:0] axi_awcache,
    input wire [2:0] axi_awprot,
    input wire [3:0] axi_awqos,
    input wire [3:0] axi_awregion,
    input wire axi_awuser,
    input wire axi_awvalid,
    output wire axi_awready,
    input wire [31:0] axi_wdata,
    input wire [3:0] axi_wstrb,
    input wire axi_wlast,
    input wire axi_wuser,
    input wire axi_wvalid,
    output wire axi_wready,
    output wire axi_bid,
    output wire [1:0] axi_bresp,
    output wire axi_buser,
    output wire axi_bvalid,
    input wire axi_bready,
    input wire axi_arid,
    input wire [31:0] axi_araddr,
    input wire [7:0] axi_arlen,
    input wire [2:0] axi_arsize,
    input wire [1:0] axi_arburst,
    input wire axi_arlock,
    input wire [3:0] axi_arcache,
    input wire [2:0] axi_arprot,
    input wire [3:0] axi_arqos,
    input wire [3:0] axi_arregion,
    input wire axi_aruser,
    input wire axi_arvalid,
    output wire axi_arready,
    output wire axi_rid,
    output wire [31:0] axi_rdata,
    output wire [1:0] axi_rresp,
    output wire axi_rlast,
    output wire axi_ruser,
    output wire axi_rvalid,
    input wire axi_rready,
    // the control registers of the core, where the number of channels is
    input wire [31:0] control_awaddr,
    input wire [2:0] control_awprot,
    input wire control_awvalid,
    output wire control_awready,
    input wire [31:0] control_wdata,
    input wire [3:0] control_wstrb,
    input wire control_wvalid,
    output wire control_wready,
    output wire [1:0] control_bresp,
    output wire control_bvalid,
    input wire control_bready,
    input wire [31:0] control_araddr,
    input wire [2:0] control_arprot,
    input wire control_arvalid,
    output wire control_arready,
    output wire [31:0] control_rdata,
    output wire [1:0] control_rresp,
    output wire control_rvalid,
    input wire control_rready
);

    AXI axi();

    assign axi.AWID = axi_awid;
    assign axi.AWADDR = axi_awaddr;
    assign axi.AWLEN = axi_awlen;
    assign axi.AWSIZE = axi_awsize;
    assign axi.AWBURST = axi_awburst;
    assign axi.AWLOCK = axi_awlock;
    assign axi.AWCACHE = axi_awcache;
    assign axi.AWPROT = axi_awprot;
    assign axi.AWQOS = axi_awqos;
    assign axi.AWREGION = axi_awregion;
    assign axi.AWUSER = axi_awuser;
    assign axi.AWVALID = axi_awvalid;
    assign axi_awready = axi.AWREADY;
    assign axi.WDATA = axi_wdata;
    assign axi.WSTRB = axi_wstrb;
    assign axi.WLAST = axi_wlast;
    assign axi.WUSER = axi_wuser;
    assign axi.WVALID = axi_wvalid;
    assign axi_wready = axi.WREADY;
    assign axi_bid = axi.BID;
    assign axi_bresp = axi.BRESP;
    assign axi_buser = axi.BUSER;
    assign axi_bvalid = axi.BVALID;
    assign axi.BREADY = axi_bready;
    assign axi.ARID = axi_arid;
    assign axi.ARADDR = axi_araddr;
    assign axi.ARLEN = axi_arlen;
    assign axi.ARSIZE = axi_arsize;
    assign axi.ARBURST = axi_arburst;
    assign axi.ARLOCK = axi_arlock;
    assign axi.ARCACHE = axi_arcache;
    assign axi.ARPROT = axi_arprot;
    assign axi.ARQOS = axi_arqos;
    assign axi.ARREGION = axi_arregion;
    assign axi.ARUSER = axi_aruser;
    assign axi.ARVALID = axi_arvalid;
    assign axi_arready = axi.ARREADY;
    assign axi_rid = axi.RID;
    assign axi_rdata = axi.RDATA;
    assign axi_rresp = axi.RRESP;
    assign axi_rlast = axi.RLAST;
    assign axi_ruser = axi.RUSER;
    assign axi_rvalid = axi.RVALID;
    assign axi.RREADY = axi_rready;

    axi_stream efi_arguments();
    axi_stream efi_results();
    axi_lite control_axi();
    axi_stream dma_write();
    axi_stream dma_read_request();
    axi_stream dma_read_response();

    assign efi_arguments.ready = 1;
    assign efi_results.valid = 0;
    assign efi_results.data = 0;
    assign efi_results.tlast = 1;

    assign control_axi.AWADDR = control_awaddr;
    assign control_axi.AWPROT = control_awprot;
    assign control_axi.AWVALID = control_awvalid;
    assign control_awready = control_axi.AWREADY;
    assign control_axi.WDATA = control_wdata;
    assign control_axi.WSTRB = control_wstrb;
    assign control_axi.WVALID = control_wvalid;
    assign control_wready = control_axi.WREADY;
    assign control_bresp = control_axi.BRESP;
    assign control_bvalid = control_axi.BVALID;
    assign control_axi.BREADY = control_bready;
    assign control_axi.ARADDR = control_araddr;
    assign control_axi.ARPROT = control_arprot;
    assign control_axi.ARVALID = control_arvalid;
    assign control_arready = control_axi.ARREADY;
    assign control_rdata = control_axi.RDATA;
    assign control_rresp = control_axi.RRESP;
    assign control_rvalid = control_axi.RVALID;
    assign control_axi.RREADY = control_rready;

    assign dma_write.valid = common_valid;
    assign dma_write.dest = common_address;
    assign dma_write.data = common_data;
    assign dma_read_request.valid = 0;
    assign dma_read_response.ready = 1;

    fCore #(
        .INIT_FILE(""),
        .DMA_BASE_ADDRESS(0),
        .ENABLE_DEBUG_INTERFACE("TRUE"),
        .RECIPROCAL_PRESENT(1),
        .BITMANIP_IMPLEMENTED(1),
        .LOGIC_IMPLEMENTED(1),
        .CONDITIONAL_SELECT_IMPLEMENTED(1)
    ) core (
        .clock(clock),
        .axi_clock(clock),
        .reset(reset),
        .reset_axi(reset),
        .run(run),
        .n_channels(),
        .done(done),
        .fault(fault),
        .efi_start(),
        .efi_arguments(efi_arguments),
        .efi_results(efi_results),
        .control_axi_in(control_axi),
        .axi(axi),
        .axis_dma_write(dma_write),
        .axis_dma_read_request(dma_read_request),
        .axis_dma_read_response(dma_read_response)
    );

    assign writeback_valid = core.result.valid;
    assign writeback_dest = core.result.destination;
    assign writeback_data = core.result.value;
    assign flag_valid = core.flags_results.valid;
    assign flag_dest = core.flags_results.destination;
    assign flag_data = core.flags_results.value;
    // the opcode the decoder registers for the ALU, it is 0 when there is nothing to issue
    assign exec_opcode = core.reg_op.opcode;

endmodule
