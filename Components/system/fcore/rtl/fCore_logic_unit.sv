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
import fcore_isa::*;

module fCore_logic_unit (
    input wire clock,
    input wire reset,
    input wire enable,
    input fcore_types::flag_operation flag_operation,
    input fcore_types::register_operation operation,
    output fcore_types::operation_result result,
    output fcore_types::operation_result flag_result
);

    always_ff@(posedge clock) begin
        result.valid <= 0;
        result.destination <= 0;
        result.value <= 0;
        if(operation.valid && enable)begin
            case(operation.opcode)
                fcore_types::land: begin
                    result.value <= operation.operand_a & operation.operand_b;
                    result.destination <= operation.destination;
                    result.valid <= 1;                 
                end
                fcore_types::lor:begin
                    result.valid <= 1;
                    result.destination <= operation.destination;
                    result.value <= operation.operand_a | operation.operand_b;
                end
                fcore_types::lnot:begin
                    result.valid <= 1;
                    result.destination <= operation.destination;
                    result.value <= ~operation.operand_a;                     
                end
                fcore_types::lxor:begin
                    result.valid <= 1;
                    result.destination <= operation.destination;
                    result.value <= operation.operand_a ^ operation.operand_b;
                end
            endcase
        end

        flag_result.valid <= enable & flag_operation.valid;
        flag_result.destination <= 0;
        flag_result.value <= 0;
        if (enable & flag_operation.valid) begin
            flag_result.destination <= flag_operation.destination_register;
            flag_result.value <= flag_operation.truth_table[{flag_operation.operand_a, flag_operation.operand_b}];
        end
    end

endmodule