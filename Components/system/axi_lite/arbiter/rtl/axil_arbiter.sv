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

// INPUTS AXI lite masters to one AXI lite bus. The writes and the reads have an owner each: a master that offers a
// write address while no write is in flight gets the writes until its response is taken, and the same for the reads.
// When more than one master asks, they take turns (round robin). Everything passes straight through.
//
// Put it in front of axil_crossbar_simplified for many masters and many slaves, or in front of a single slave that
// more than one master uses. The widths come from axi_out, the masters have to be the same. Reset is active low.

module axil_arbiter #(
    parameter INPUTS = 2
) (
    input wire clock,
    input wire reset,
    axi_lite.slave axi_in [INPUTS-1:0],
    axi_lite.master axi_out
);

    localparam ADDR_WIDTH = axi_out.ADDR_WIDTH;
    localparam DATA_WIDTH = axi_out.DATA_WIDTH;
    localparam INDEX_WIDTH = INPUTS > 1 ? $clog2(INPUTS) : 1;

    // the signals of axi_in as plain arrays, as an array of interfaces can not be indexed with a signal
    wire [ADDR_WIDTH-1:0] master_AWADDR [INPUTS-1:0];
    wire [2:0] master_AWPROT [INPUTS-1:0];
    wire [INPUTS-1:0] master_AWVALID;
    wire [DATA_WIDTH-1:0] master_WDATA [INPUTS-1:0];
    wire [DATA_WIDTH/8-1:0] master_WSTRB [INPUTS-1:0];
    wire [INPUTS-1:0] master_WVALID;
    wire [INPUTS-1:0] master_BREADY;
    wire [ADDR_WIDTH-1:0] master_ARADDR [INPUTS-1:0];
    wire [2:0] master_ARPROT [INPUTS-1:0];
    wire [INPUTS-1:0] master_ARVALID;
    wire [INPUTS-1:0] master_RREADY;

    reg [INPUTS-1:0] master_AWREADY;
    reg [INPUTS-1:0] master_WREADY;
    reg [INPUTS-1:0] master_BVALID;
    reg [INPUTS-1:0] master_ARREADY;
    reg [INPUTS-1:0] master_RVALID;

    typedef struct packed {
        reg found;
        reg [INDEX_WIDTH-1:0] index;
    } master_selection;

    // the first master that asks, looking from first_in_line on
    function automatic master_selection next_in_line(input reg [INPUTS-1:0] requests, input reg [INDEX_WIDTH-1:0] first_in_line);
        master_selection master;
        int candidate;
        master.found = 0;
        master.index = 0;
        for(int i = INPUTS-1; i >= 0; i--) begin
            candidate = (int'(first_in_line) + i) % INPUTS;
            if(requests[candidate]) begin
                master.found = 1;
                master.index = candidate[INDEX_WIDTH-1:0];
            end
        end
        return master;
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    //                                WRITES                                  //
    ////////////////////////////////////////////////////////////////////////////

    // a write is in flight from the cycle its address is first offered on axi_out to its response handshake. The owner
    // is fixed from that first cycle, as a valid that is offered can not change until it is taken
    reg in_write;
    reg [INDEX_WIDTH-1:0] write_owner;
    reg [INDEX_WIDTH-1:0] write_first_in_line;
    reg write_address_done;
    reg write_data_done;

    wire master_selection next_write_owner = next_in_line(master_AWVALID, write_first_in_line);

    // the master the write channels are connected to in this cycle
    reg [INDEX_WIDTH-1:0] write_master;
    reg write_master_connected;

    always_comb begin
        if(in_write) begin
            write_master = write_owner;
            write_master_connected = 1;
        end else begin
            write_master = next_write_owner.index;
            write_master_connected = next_write_owner.found;
        end
    end

    always_ff @(posedge clock) begin
        if(!reset) begin
            in_write <= 0;
            write_owner <= 0;
            write_first_in_line <= 0;
            write_address_done <= 0;
            write_data_done <= 0;
        end else begin
            if(!in_write && next_write_owner.found) begin
                in_write <= 1;
                write_owner <= next_write_owner.index;
            end
            if(axi_out.AWVALID && axi_out.AWREADY) begin
                write_address_done <= 1;
            end
            if(axi_out.WVALID && axi_out.WREADY) begin
                write_data_done <= 1;
            end
            if(axi_out.BVALID && axi_out.BREADY) begin
                in_write <= 0;
                write_address_done <= 0;
                write_data_done <= 0;
                write_first_in_line <= write_owner == INPUTS-1 ? 0 : write_owner + 1;
            end
        end
    end

    // AW: from the master that owns the writes, until it is taken once
    always_comb begin
        master_AWREADY = 0;
        axi_out.AWVALID = 0;
        axi_out.AWADDR = master_AWADDR[write_master];
        axi_out.AWPROT = master_AWPROT[write_master];
        if(write_master_connected && !write_address_done) begin
            axi_out.AWVALID = master_AWVALID[write_master];
            master_AWREADY[write_master] = axi_out.AWREADY;
        end
    end

    // W: from the same master, already while its address is offered, until it is taken once
    always_comb begin
        master_WREADY = 0;
        axi_out.WVALID = 0;
        axi_out.WDATA = master_WDATA[write_master];
        axi_out.WSTRB = master_WSTRB[write_master];
        if(write_master_connected && !write_data_done) begin
            axi_out.WVALID = master_WVALID[write_master];
            master_WREADY[write_master] = axi_out.WREADY;
        end
    end

    // B: back to the master that owns the writes
    always_comb begin
        master_BVALID = 0;
        axi_out.BREADY = 0;
        if(in_write) begin
            master_BVALID[write_owner] = axi_out.BVALID;
            axi_out.BREADY = master_BREADY[write_owner];
        end
    end

    ////////////////////////////////////////////////////////////////////////////
    //                                 READS                                  //
    ////////////////////////////////////////////////////////////////////////////

    // a read is in flight from the cycle its address is first offered on axi_out to its data handshake
    reg in_read;
    reg [INDEX_WIDTH-1:0] read_owner;
    reg [INDEX_WIDTH-1:0] read_first_in_line;
    reg read_address_done;

    wire master_selection next_read_owner = next_in_line(master_ARVALID, read_first_in_line);

    reg [INDEX_WIDTH-1:0] read_master;
    reg read_master_connected;

    always_comb begin
        if(in_read) begin
            read_master = read_owner;
            read_master_connected = 1;
        end else begin
            read_master = next_read_owner.index;
            read_master_connected = next_read_owner.found;
        end
    end

    always_ff @(posedge clock) begin
        if(!reset) begin
            in_read <= 0;
            read_owner <= 0;
            read_first_in_line <= 0;
            read_address_done <= 0;
        end else begin
            if(!in_read && next_read_owner.found) begin
                in_read <= 1;
                read_owner <= next_read_owner.index;
            end
            if(axi_out.ARVALID && axi_out.ARREADY) begin
                read_address_done <= 1;
            end
            if(axi_out.RVALID && axi_out.RREADY) begin
                in_read <= 0;
                read_address_done <= 0;
                read_first_in_line <= read_owner == INPUTS-1 ? 0 : read_owner + 1;
            end
        end
    end

    // AR: from the master that owns the reads, until it is taken once
    always_comb begin
        master_ARREADY = 0;
        axi_out.ARVALID = 0;
        axi_out.ARADDR = master_ARADDR[read_master];
        axi_out.ARPROT = master_ARPROT[read_master];
        if(read_master_connected && !read_address_done) begin
            axi_out.ARVALID = master_ARVALID[read_master];
            master_ARREADY[read_master] = axi_out.ARREADY;
        end
    end

    // R: back to the master that owns the reads, the data goes to all of them
    always_comb begin
        master_RVALID = 0;
        axi_out.RREADY = 0;
        if(in_read) begin
            master_RVALID[read_owner] = axi_out.RVALID;
            axi_out.RREADY = master_RREADY[read_owner];
        end
    end

    ////////////////////////////////////////////////////////////////////////////
    //                    WIRING TO THE MASTER INTERFACES                     //
    ////////////////////////////////////////////////////////////////////////////

    assign axi_out.BASE_ADDRESS = axi_in[0].BASE_ADDRESS;

    for(genvar i = 0; i < INPUTS; i++) begin : master_wiring
        assign master_AWADDR[i] = axi_in[i].AWADDR;
        assign master_AWPROT[i] = axi_in[i].AWPROT;
        assign master_AWVALID[i] = axi_in[i].AWVALID;
        assign axi_in[i].AWREADY = master_AWREADY[i];

        assign master_WDATA[i] = axi_in[i].WDATA;
        assign master_WSTRB[i] = axi_in[i].WSTRB;
        assign master_WVALID[i] = axi_in[i].WVALID;
        assign axi_in[i].WREADY = master_WREADY[i];

        // the response goes to every master, only the owner sees VALID
        assign axi_in[i].BRESP = axi_out.BRESP;
        assign axi_in[i].BVALID = master_BVALID[i];
        assign master_BREADY[i] = axi_in[i].BREADY;

        assign master_ARADDR[i] = axi_in[i].ARADDR;
        assign master_ARPROT[i] = axi_in[i].ARPROT;
        assign master_ARVALID[i] = axi_in[i].ARVALID;
        assign axi_in[i].ARREADY = master_ARREADY[i];

        assign axi_in[i].RDATA = axi_out.RDATA;
        assign axi_in[i].RRESP = axi_out.RRESP;
        assign axi_in[i].RVALID = master_RVALID[i];
        assign master_RREADY[i] = axi_in[i].RREADY;
    end

endmodule
