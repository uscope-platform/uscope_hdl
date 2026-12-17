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

// waveform_generator with plain ports, Verilator can not have interface ports on the top level module
module waveform_generator_shim (
    input wire clock,
    input wire reset,
    input wire trigger,
    output wire active,
    input wire [31:0] axi_in_awaddr,
    input wire [2:0] axi_in_awprot,
    input wire axi_in_awvalid,
    output wire axi_in_awready,
    input wire [31:0] axi_in_wdata,
    input wire [3:0] axi_in_wstrb,
    input wire axi_in_wvalid,
    output wire axi_in_wready,
    output wire [1:0] axi_in_bresp,
    output wire axi_in_bvalid,
    input wire axi_in_bready,
    input wire [31:0] axi_in_araddr,
    input wire [2:0] axi_in_arprot,
    input wire axi_in_arvalid,
    output wire axi_in_arready,
    output wire [31:0] axi_in_rdata,
    output wire [1:0] axi_in_rresp,
    output wire axi_in_rvalid,
    input wire axi_in_rready,
    output wire out_valid,
    output wire [15:0] out_data,
    output wire [31:0] out_dest,
    output wire [31:0] out_user,
    output wire out_tlast
);

    axi_lite axil();
    assign axil.AWADDR = axi_in_awaddr;
    assign axil.AWPROT = axi_in_awprot;
    assign axil.AWVALID = axi_in_awvalid;
    assign axi_in_awready = axil.AWREADY;
    assign axil.WDATA = axi_in_wdata;
    assign axil.WSTRB = axi_in_wstrb;
    assign axil.WVALID = axi_in_wvalid;
    assign axi_in_wready = axil.WREADY;
    assign axi_in_bresp = axil.BRESP;
    assign axi_in_bvalid = axil.BVALID;
    assign axil.BREADY = axi_in_bready;
    assign axil.ARADDR = axi_in_araddr;
    assign axil.ARPROT = axi_in_arprot;
    assign axil.ARVALID = axi_in_arvalid;
    assign axi_in_arready = axil.ARREADY;
    assign axi_in_rdata = axil.RDATA;
    assign axi_in_rresp = axil.RRESP;
    assign axi_in_rvalid = axil.RVALID;
    assign axil.RREADY = axi_in_rready;
    assign axil.BASE_ADDRESS = 0;

    // 16 bits wide, the sine core takes its sample width from this
    axi_stream #(.DATA_WIDTH(16)) data_out();
    assign data_out.ready = 1'b1;
    assign out_valid = data_out.valid;
    assign out_data = data_out.data;
    assign out_dest = data_out.dest;
    assign out_user = data_out.user;
    assign out_tlast = data_out.tlast;

    // one trace per waveform for the viewer: the output carries all the channels one after the other, this holds
    // the last sample of each, told apart by dest
    logic signed [15:0] sine_wave = 0;
    logic signed [15:0] square_wave = 0;
    logic signed [15:0] triangle_wave = 0;

    always_ff @(posedge clock) begin
        if(out_valid) begin
            case (out_dest)
                0: sine_wave <= out_data;
                1: square_wave <= out_data;
                2: triangle_wave <= out_data;
                default: ;
            endcase
        end
    end

    waveform_generator #(
        .N_OUTPUTS(3)
    ) dut (
        .clock(clock),
        .reset(reset),
        .trigger(trigger),
        .active(active),
        .axi_in(axil),
        .data_out(data_out)
    );

endmodule
