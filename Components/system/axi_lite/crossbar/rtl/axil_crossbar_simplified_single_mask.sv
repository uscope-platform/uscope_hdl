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

// axil_crossbar_simplified for the common case where every slave has the same mask: a list of bases, slave 0 first,
// and one mask for all of them.
//
//     .SLAVE_ADDR('{'h43C0_0000, 'h43C1_0000, 'h43C2_0000}),
//     .SLAVE_MASK('hF0000)

module axil_crossbar_simplified_single_mask import axil_crossbar_types::*; #(
    parameter OUTPUTS = 8,
    parameter string REGISTERED = "NONE",
    parameter [63:0] SLAVE_ADDR [0:OUTPUTS-1] = '{default: 0},
    parameter [63:0] SLAVE_MASK = 64'hF0000
) (
    input wire clock,
    input wire reset,
    axi_lite.slave axi_in,
    axi_lite.master axi_out [OUTPUTS-1:0]
);

    typedef slave_window [0:OUTPUTS-1] slave_map;

    function automatic slave_map windows();
        for(int i = 0; i < OUTPUTS; i++) begin
            windows[i].base = SLAVE_ADDR[i];
            windows[i].mask = SLAVE_MASK;
        end
    endfunction

    axil_crossbar_simplified #(
        .OUTPUTS(OUTPUTS),
        .REGISTERED(REGISTERED),
        .SLAVES(windows())
    ) crossbar (
        .clock(clock),
        .reset(reset),
        .axi_in(axi_in),
        .axi_out(axi_out)
    );

endmodule
