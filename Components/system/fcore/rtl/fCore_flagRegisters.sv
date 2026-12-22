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

module fCore_flagRegisters #(
    string ENABLE_DEBUG_INTERFACE = "FALSE"
)(
    input wire clock,
    input wire reset,
    input fcore_types::flag_operation read_in,
    output fcore_types::flag_operation read_out,
    axi_stream.slave write_if,
    fcore_debug_if.slave debug_if
);

    reg [2**$bits(read_in.address_a)-1:0] flag_registers = '{default:0};


    always_ff @(posedge clock)begin
        if(reset)begin
            flag_registers <= '0;
        end else begin
            if(write_if.valid)begin
                flag_registers[write_if.dest] <= write_if.data[0];
            end
        end


        read_out <= read_in;
        read_out.operand_a <= flag_registers[read_in.address_a];
        read_out.operand_b <= flag_registers[read_in.address_b];
    end


endmodule
