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

module fCore_compare_unit (
    input wire clock,
    input wire reset,
    input wire enable,
    input fcore_types::register_operation operation,
    output fcore_types::operation_result result
);



    // The unit takes two clocks: the operands come late, straight from the register file and its multiplexer, so they
    // are registered, and compared in the next one. The toolchain has to know this latency
    reg stage_1_valid = 0;
    reg [31:0] s1_operand_a;
    reg [31:0] s1_operand_b;
    reg [31:0] s1_operation;
    reg [31:0] s1_flag;

    always_ff @(posedge clock) begin
        stage_1_valid <= operation.valid && enable;
        s1_operand_a <= operation.operand_a;
        s1_operand_b <= operation.operand_b;
        s1_operation <= operation.opcode;
        s1_flag <= operation.destination;
    end

    // floats are sign and magnitude: comparing them as signed integers gets the order of two negative ones backwards
    wire greater;
    assign greater = (s1_operand_a[31] & s1_operand_b[31]) ? s1_operand_a < s1_operand_b : $signed(s1_operand_a) > $signed(s1_operand_b);

    always_ff @(posedge clock) begin
        result.valid <= 0;
        result.destination <= 0;
        result.value <= 0;
        if(stage_1_valid)begin
            case(s1_operation)
                fcore_types::bgt: begin // GREATER THAN
                    if(greater) begin
                        result.value <= 1'b1;
                    end else begin
                        result.value <= 0;
                    end
                end
                fcore_types::ble: begin // LESS THAN OR EQUAL
                    if(!greater) begin
                        result.value <= 1'b1;
                    end else begin
                        result.value <= 0;
                    end
                end
                fcore_types::beq: begin // EQUAL
                    if(s1_operand_a == s1_operand_b) begin
                        result.value <= 1'b1;
                    end else begin
                        result.value <= 0;
                    end
                end
                fcore_types::bne: begin // NOT EQUAL
                    if(s1_operand_a != s1_operand_b) begin
                        result.value <= 1'b1;
                    end else begin
                        result.value <= 0;
                    end
                end
            endcase
            result.destination <= s1_flag;
            result.valid <= 1;
        end
    end

endmodule