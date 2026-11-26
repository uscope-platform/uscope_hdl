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

// One master to OUTPUTS slaves AXI lite router. Everything passes straight through to the slave the address selects,
// one write and one read at a time. An address that matches no slave is answered with DECERR. Reset is active low.
//
// REGISTERED puts axil_register_slice stages around the router, each costs about two cycles per transaction:
//   "NONE"     no registers, everything passes straight through
//   "INPUT"    one slice on axi_in, cuts the paths to and from the master
//   "OUTPUTS"  one slice on every axi_out, cuts the paths to and from the slaves
//   "BOTH"     both, nothing goes through the crossbar combinationally
//
// The address map is one window per slave, slave 0 first. A slave answers the addresses where
// address & mask == base & mask:
//
//     .SLAVES('{
//         '{base: 'h43C0_0000, mask: 'hF0000},
//         '{base: 'h43C1_0000, mask: 'hF0000},
//         '{base: 'h43D2_0000, mask: 'hFF0000}
//     })
//
// Two slaves that answer the same address are an error at elaboration.

package axil_crossbar_types;
    // 64 bits fits any interface address width, only the bits of the interface are used
    typedef struct packed {
        reg [63:0] base;
        reg [63:0] mask;
    } slave_window;
endpackage

module axil_crossbar_simplified import axil_crossbar_types::*; #(
    parameter OUTPUTS = 8,
    parameter string REGISTERED = "NONE",
    parameter slave_window [0:OUTPUTS-1] SLAVES = '{default: '{base: 0, mask: 0}}
) (
    input wire clock,
    input wire reset,
    axi_lite.slave axi_in,
    axi_lite.master axi_out [OUTPUTS-1:0]
);

    localparam ADDR_WIDTH = axi_in.ADDR_WIDTH;
    localparam DATA_WIDTH = axi_in.DATA_WIDTH;
    localparam INDEX_WIDTH = OUTPUTS > 1 ? $clog2(OUTPUTS) : 1;
    localparam [1:0] DECERR = 2'b11;

    localparam REGISTER_INPUT = REGISTERED == "INPUT" || REGISTERED == "BOTH";
    localparam REGISTER_OUTPUTS = REGISTERED == "OUTPUTS" || REGISTERED == "BOTH";

    if(REGISTERED != "NONE" && REGISTERED != "INPUT" && REGISTERED != "OUTPUTS" && REGISTERED != "BOTH") begin : bad_registered
        $error("axil_crossbar_simplified: REGISTERED is \"%s\", it has to be \"NONE\", \"INPUT\", \"OUTPUTS\" or \"BOTH\"", REGISTERED);
    end

    // the master port, after the input register stage when there is one
    axi_lite #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH)) master_bus ();

    axil_register_slice #(
        .REGISTERED(REGISTER_INPUT)
    ) input_stage (
        .clock(clock),
        .reset(reset),
        .axi_in(axi_in),
        .axi_out(master_bus)
    );


    // the slave ports, before the output register stages, as plain arrays, as an array of interfaces can not be indexed
    // with a signal
    reg [OUTPUTS-1:0] slave_AWVALID;
    reg [OUTPUTS-1:0] slave_WVALID;
    reg [OUTPUTS-1:0] slave_BREADY;
    reg [OUTPUTS-1:0] slave_ARVALID;
    reg [OUTPUTS-1:0] slave_RREADY;

    wire [OUTPUTS-1:0] slave_AWREADY;
    wire [OUTPUTS-1:0] slave_WREADY;
    wire [OUTPUTS-1:0] slave_BVALID;
    wire [1:0] slave_BRESP [OUTPUTS-1:0];
    wire [OUTPUTS-1:0] slave_ARREADY;
    wire [OUTPUTS-1:0] slave_RVALID;
    wire [DATA_WIDTH-1:0] slave_RDATA [OUTPUTS-1:0];
    wire [1:0] slave_RRESP [OUTPUTS-1:0];

    typedef struct packed {
        reg unmapped;
        reg [INDEX_WIDTH-1:0] index;
    } slave_selection;

    ////////////////////////////////////////////////////////////////////////////
    //                             ADDRESS MAP                                //
    ////////////////////////////////////////////////////////////////////////////

    function automatic reg [ADDR_WIDTH-1:0] slave_base(input int slave);
        return SLAVES[slave].base[ADDR_WIDTH-1:0];
    endfunction

    function automatic reg [ADDR_WIDTH-1:0] slave_mask(input int slave);
        return SLAVES[slave].mask[ADDR_WIDTH-1:0];
    endfunction

    // two windows share an address when the bits that both masks look at are the same in the two bases
    for(genvar first = 0; first < OUTPUTS; first++) begin : address_map_check
        for(genvar second = first + 1; second < OUTPUTS; second++) begin : against
            if(((slave_base(first) ^ slave_base(second)) & slave_mask(first) & slave_mask(second)) == 0) begin : overlap
                $error("axil_crossbar_simplified: slave %0d and slave %0d answer the same addresses", first, second);
            end
        end
    end

    // which slave an address belongs to
    function automatic slave_selection decode(input reg [ADDR_WIDTH-1:0] address);
        slave_selection slave;
        slave.unmapped = 1;
        slave.index = 0;
        for(int i = 0; i < OUTPUTS; i++) begin
            if((address & slave_mask(i)) == (slave_base(i) & slave_mask(i))) begin
                slave.unmapped = 0;
                slave.index = i[INDEX_WIDTH-1:0];
            end
        end
        return slave;
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    //                                WRITES                                  //
    ////////////////////////////////////////////////////////////////////////////

    // the slave the incoming write address selects
    wire slave_selection new_write_slave = decode(master_bus.AWADDR);

    // a write is in flight from the address handshake to the response handshake
    reg in_write;
    slave_selection write_slave;
    // the data has been handed over, which can happen before the address handshake
    reg write_data_done;

    always_ff @(posedge clock) begin
        if(!reset) begin
            in_write <= 0;
            write_slave <= 0;
            write_data_done <= 0;
        end else begin
            if(!in_write && master_bus.AWVALID && master_bus.AWREADY) begin
                in_write <= 1;
                write_slave <= new_write_slave;
            end
            if(master_bus.WVALID && master_bus.WREADY) begin
                write_data_done <= 1;
            end
            if(master_bus.BVALID && master_bus.BREADY) begin
                in_write <= 0;
                write_data_done <= 0;
            end
        end
    end

    // AW: goes to the slave it selects, an unmapped one is taken by the router
    always_comb begin
        slave_AWVALID = 0;
        master_bus.AWREADY = 0;
        if(!in_write) begin
            if(new_write_slave.unmapped) begin
                master_bus.AWREADY = 1;
            end else begin
                slave_AWVALID[new_write_slave.index] = master_bus.AWVALID;
                master_bus.AWREADY = slave_AWREADY[new_write_slave.index];
            end
        end
    end

    // W: goes to the same slave as the address, already while the address is being offered, as some slaves
    // (the Xilinx template for one) only take the address once they see the data. For an unmapped address the
    // router takes it
    slave_selection data_slave;
    reg data_slave_known;

    always_comb begin
        if(in_write) begin
            data_slave = write_slave;
            data_slave_known = 1;
        end else begin
            data_slave = new_write_slave;
            data_slave_known = master_bus.AWVALID;
        end
    end

    always_comb begin
        slave_WVALID = 0;
        master_bus.WREADY = 0;
        if(data_slave_known && !write_data_done) begin
            if(data_slave.unmapped) begin
                master_bus.WREADY = 1;
            end else begin
                slave_WVALID[data_slave.index] = master_bus.WVALID;
                master_bus.WREADY = slave_WREADY[data_slave.index];
            end
        end
    end

    // B: comes from the slave the address went to, for an unmapped address the router answers DECERR
    always_comb begin
        slave_BREADY = 0;
        master_bus.BVALID = 0;
        master_bus.BRESP = 0;
        if(in_write) begin
            if(write_slave.unmapped) begin
                master_bus.BVALID = write_data_done;
                master_bus.BRESP = DECERR;
            end else begin
                slave_BREADY[write_slave.index] = master_bus.BREADY;
                master_bus.BVALID = slave_BVALID[write_slave.index];
                master_bus.BRESP = slave_BRESP[write_slave.index];
            end
        end
    end

    ////////////////////////////////////////////////////////////////////////////
    //                                 READS                                  //
    ////////////////////////////////////////////////////////////////////////////

    // the slave the incoming read address selects
    wire slave_selection new_read_slave = decode(master_bus.ARADDR);

    // a read is in flight from the address handshake to the data handshake
    reg in_read;
    slave_selection read_slave;

    always_ff @(posedge clock) begin
        if(!reset) begin
            in_read <= 0;
            read_slave <= 0;
        end else if(!in_read) begin
            if(master_bus.ARVALID && master_bus.ARREADY) begin
                in_read <= 1;
                read_slave <= new_read_slave;
            end
        end else begin
            if(master_bus.RVALID && master_bus.RREADY) in_read <= 0;
        end
    end

    // AR: goes to the slave it selects, an unmapped one is taken by the router
    always_comb begin
        slave_ARVALID = 0;
        master_bus.ARREADY = 0;
        if(!in_read) begin
            if(new_read_slave.unmapped) begin
                master_bus.ARREADY = 1;
            end else begin
                slave_ARVALID[new_read_slave.index] = master_bus.ARVALID;
                master_bus.ARREADY = slave_ARREADY[new_read_slave.index];
            end
        end
    end

    // R: comes from the slave the address went to, for an unmapped address the router answers DECERR
    always_comb begin
        slave_RREADY = 0;
        master_bus.RVALID = 0;
        master_bus.RDATA = 0;
        master_bus.RRESP = 0;
        if(in_read) begin
            if(read_slave.unmapped) begin
                master_bus.RVALID = 1;
                master_bus.RRESP = DECERR;
            end else begin
                slave_RREADY[read_slave.index] = master_bus.RREADY;
                master_bus.RVALID = slave_RVALID[read_slave.index];
                master_bus.RDATA = slave_RDATA[read_slave.index];
                master_bus.RRESP = slave_RRESP[read_slave.index];
            end
        end
    end

    ////////////////////////////////////////////////////////////////////////////
    //                    WIRING TO THE SLAVE INTERFACES                      //
    ////////////////////////////////////////////////////////////////////////////

    // the slave ports, before the output register stages when there are any
    axi_lite #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH)) slave_bus [OUTPUTS-1:0] ();

    for(genvar i = 0; i < OUTPUTS; i++) begin : slave_wiring
        assign slave_bus[i].BASE_ADDRESS = slave_base(i);

        // address and data go to every slave, only the selected one sees VALID
        assign slave_bus[i].AWADDR = master_bus.AWADDR;
        assign slave_bus[i].AWPROT = master_bus.AWPROT;
        assign slave_bus[i].AWVALID = slave_AWVALID[i];
        assign slave_AWREADY[i] = slave_bus[i].AWREADY;

        assign slave_bus[i].WDATA = master_bus.WDATA;
        assign slave_bus[i].WSTRB = master_bus.WSTRB;
        assign slave_bus[i].WVALID = slave_WVALID[i];
        assign slave_WREADY[i] = slave_bus[i].WREADY;

        assign slave_BVALID[i] = slave_bus[i].BVALID;
        assign slave_BRESP[i] = slave_bus[i].BRESP;
        assign slave_bus[i].BREADY = slave_BREADY[i];

        assign slave_bus[i].ARADDR = master_bus.ARADDR;
        assign slave_bus[i].ARPROT = master_bus.ARPROT;
        assign slave_bus[i].ARVALID = slave_ARVALID[i];
        assign slave_ARREADY[i] = slave_bus[i].ARREADY;

        assign slave_RVALID[i] = slave_bus[i].RVALID;
        assign slave_RDATA[i] = slave_bus[i].RDATA;
        assign slave_RRESP[i] = slave_bus[i].RRESP;
        assign slave_bus[i].RREADY = slave_RREADY[i];

        axil_register_slice #(
            .REGISTERED(REGISTER_OUTPUTS)
        ) output_stage (
            .clock(clock),
            .reset(reset),
            .axi_in(slave_bus[i]),
            .axi_out(axi_out[i])
        );
    end

endmodule
