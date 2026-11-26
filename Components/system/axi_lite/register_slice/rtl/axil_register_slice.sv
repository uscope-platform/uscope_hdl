// Copyright 2021 Filippo Savi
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

// AXI lite register slice: every channel goes through an axil_skid_buffer, which registers valid, data and ready, so
// no path goes from axi_in to axi_out combinationally. With REGISTERED at 0 it is just wires. The widths come from
// axi_in, axi_out has to be the same. Reset is active low.

module axil_register_slice #(
    parameter REGISTERED = 1
) (
    input wire clock,
    input wire reset,
    axi_lite.slave axi_in,
    axi_lite.master axi_out
);

    localparam ADDR_WIDTH = axi_in.ADDR_WIDTH;
    localparam DATA_WIDTH = axi_in.DATA_WIDTH;

    assign axi_out.BASE_ADDRESS = axi_in.BASE_ADDRESS;

    if(REGISTERED) begin : registered

        axil_skid_buffer #(
            .REGISTER_OUTPUT(1),
            .DATA_WIDTH(ADDR_WIDTH + 3)
        ) write_address (
            .clock(clock),
            .reset(reset),
            .in_valid(axi_in.AWVALID),
            .in_ready(axi_in.AWREADY),
            .in_data({axi_in.AWADDR, axi_in.AWPROT}),
            .out_valid(axi_out.AWVALID),
            .out_ready(axi_out.AWREADY),
            .out_data({axi_out.AWADDR, axi_out.AWPROT})
        );

        axil_skid_buffer #(
            .REGISTER_OUTPUT(1),
            .DATA_WIDTH(DATA_WIDTH + DATA_WIDTH/8)
        ) write_data (
            .clock(clock),
            .reset(reset),
            .in_valid(axi_in.WVALID),
            .in_ready(axi_in.WREADY),
            .in_data({axi_in.WDATA, axi_in.WSTRB}),
            .out_valid(axi_out.WVALID),
            .out_ready(axi_out.WREADY),
            .out_data({axi_out.WDATA, axi_out.WSTRB})
        );

        axil_skid_buffer #(
            .REGISTER_OUTPUT(1),
            .DATA_WIDTH(2)
        ) write_response (
            .clock(clock),
            .reset(reset),
            .in_valid(axi_out.BVALID),
            .in_ready(axi_out.BREADY),
            .in_data(axi_out.BRESP),
            .out_valid(axi_in.BVALID),
            .out_ready(axi_in.BREADY),
            .out_data(axi_in.BRESP)
        );

        axil_skid_buffer #(
            .REGISTER_OUTPUT(1),
            .DATA_WIDTH(ADDR_WIDTH + 3)
        ) read_address (
            .clock(clock),
            .reset(reset),
            .in_valid(axi_in.ARVALID),
            .in_ready(axi_in.ARREADY),
            .in_data({axi_in.ARADDR, axi_in.ARPROT}),
            .out_valid(axi_out.ARVALID),
            .out_ready(axi_out.ARREADY),
            .out_data({axi_out.ARADDR, axi_out.ARPROT})
        );

        axil_skid_buffer #(
            .REGISTER_OUTPUT(1),
            .DATA_WIDTH(DATA_WIDTH + 2)
        ) read_data (
            .clock(clock),
            .reset(reset),
            .in_valid(axi_out.RVALID),
            .in_ready(axi_out.RREADY),
            .in_data({axi_out.RDATA, axi_out.RRESP}),
            .out_valid(axi_in.RVALID),
            .out_ready(axi_in.RREADY),
            .out_data({axi_in.RDATA, axi_in.RRESP})
        );

    end else begin : direct

        assign axi_out.AWADDR = axi_in.AWADDR;
        assign axi_out.AWPROT = axi_in.AWPROT;
        assign axi_out.AWVALID = axi_in.AWVALID;
        assign axi_in.AWREADY = axi_out.AWREADY;

        assign axi_out.WDATA = axi_in.WDATA;
        assign axi_out.WSTRB = axi_in.WSTRB;
        assign axi_out.WVALID = axi_in.WVALID;
        assign axi_in.WREADY = axi_out.WREADY;

        assign axi_in.BRESP = axi_out.BRESP;
        assign axi_in.BVALID = axi_out.BVALID;
        assign axi_out.BREADY = axi_in.BREADY;

        assign axi_out.ARADDR = axi_in.ARADDR;
        assign axi_out.ARPROT = axi_in.ARPROT;
        assign axi_out.ARVALID = axi_in.ARVALID;
        assign axi_in.ARREADY = axi_out.ARREADY;

        assign axi_in.RDATA = axi_out.RDATA;
        assign axi_in.RRESP = axi_out.RRESP;
        assign axi_in.RVALID = axi_out.RVALID;
        assign axi_out.RREADY = axi_in.RREADY;

    end

endmodule
