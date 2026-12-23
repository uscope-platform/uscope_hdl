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

`timescale 10ns / 1ns

module fCore_bitmanip_unit#(
    parameter OPCODE_WIDTH = 6
)(
    input wire clock,
    input wire reset,
    input wire enable,
    input wire flag_in,
    input fcore_types::register_operation operation,
    output fcore_types::operation_result result
);


    wire [15:0] popcount_in_partition_0;
    wire [15:0] popcount_in_partition_1;
    assign popcount_in_partition_0 = operation.operand_a[15:0];
    assign popcount_in_partition_1 = operation.operand_a[31:16];

    reg [5:0] popcount_partials [1:0] = '{default:0};
    reg [31:0] popcount_user = 0;
    reg s1_popcount_valid = 0;

    always_ff @(posedge clock) begin
        result.valid <= 0;
        result.destination <= 0;
        result.value <= 0;
        s1_popcount_valid <= 0;
        if(enable & operation.valid)begin
            case(operation.opcode)
                fcore_types::popcnt:begin
                    s1_popcount_valid <= 1;
                    popcount_partials[0] <= popcount_in_partition_0[0] + popcount_in_partition_0[1] + popcount_in_partition_0[2] + popcount_in_partition_0[3] + popcount_in_partition_0[4] + popcount_in_partition_0[5] + popcount_in_partition_0[6] + popcount_in_partition_0[7] + popcount_in_partition_0[8] + popcount_in_partition_0[9] + popcount_in_partition_0[10] + popcount_in_partition_0[11] + popcount_in_partition_0[12] + popcount_in_partition_0[13] + popcount_in_partition_0[14] + popcount_in_partition_0[15];
                    popcount_partials[1] <= popcount_in_partition_1[0] + popcount_in_partition_1[1] + popcount_in_partition_1[2] + popcount_in_partition_1[3] + popcount_in_partition_1[4] + popcount_in_partition_1[5] + popcount_in_partition_1[6] + popcount_in_partition_1[7] + popcount_in_partition_1[8] + popcount_in_partition_1[9] + popcount_in_partition_1[10] + popcount_in_partition_1[11] + popcount_in_partition_1[12] + popcount_in_partition_1[13] + popcount_in_partition_1[14] + popcount_in_partition_1[15];
                    popcount_user <= operation.destination;
                end
                fcore_types::bsel:begin
                    result.valid <= 1;
                    result.destination <= operation.destination;
                    result.value <= operation.operand_a[31:0];
                    result.value <= operation.operand_a[operation.operand_b[4:0]];
                end
                fcore_types::bset:begin
                    result.valid <= 1;
                    result.destination <= operation.destination;
                    result.value <= operation.operand_a[31:0];
                    result.value[operation.operand_b[4:0]] <= flag_in;
                end
            endcase
        end
        if(s1_popcount_valid)begin
            result.value <= popcount_partials[0] + popcount_partials[1];
            result.valid <= 1;
            result.destination <= popcount_user;
        end 
    end

endmodule