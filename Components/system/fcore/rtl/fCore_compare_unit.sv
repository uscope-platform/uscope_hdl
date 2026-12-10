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

module fCore_compare_unit #(
    FULL_COMPARE = 0
)(
    input wire clock,
    input wire reset,
    input wire enable,
    axi_stream.slave operand_a,
    axi_stream.slave operand_b,
    axi_stream.slave operand_c,
    axi_stream.slave operation,
    axi_stream.master result
);



    wire [31:0] comparison_result;
    generate 
        if(FULL_COMPARE)begin
            assign comparison_result = {32{1'b1}};
        end else begin
            assign comparison_result = 1;
        end
    endgenerate


    // The unit takes two clocks: the operands come late, straight from the register file and its multiplexer, so they
    // are registered, and compared in the next one. The toolchain has to know this latency
    reg stage_1_valid = 0;
    reg [31:0] s1_operand_a;
    reg [31:0] s1_operand_b;
    reg [31:0] s1_operand_c;
    reg [31:0] s1_operation;
    reg [31:0] s1_user;

    always_ff @(posedge clock) begin
        stage_1_valid <= operand_a.valid && enable;
        s1_operand_a <= operand_a.data;
        s1_operand_b <= operand_b.data;
        s1_operand_c <= operand_c.data;
        s1_operation <= operation.data;
        s1_user <= operand_a.user;
    end

    // floats are sign and magnitude: comparing them as signed integers gets the order of two negative ones backwards
    wire greater;
    assign greater = (s1_operand_a[31] & s1_operand_b[31]) ? s1_operand_a < s1_operand_b : $signed(s1_operand_a) > $signed(s1_operand_b);

    always_ff @(posedge clock) begin
        result.valid <= 0;
        result.user <= 0;
        result.data <= 0;
        if(stage_1_valid)begin
            case(s1_operation)
                'b000001:begin // Conditional select
                    if(s1_operand_a)
                        result.data <= s1_operand_b;
                    else
                        result.data <= s1_operand_c;
                end
                'b100100:begin // GREATER THAN
                    if(greater) begin
                        result.data <= comparison_result;
                    end else begin
                        result.data <= 0;
                    end
                end
                'b011100:begin // LESS THAN OR EQUAL
                    if(!greater) begin
                        result.data <= comparison_result;
                    end else begin
                        result.data <= 0;
                    end
                end
                'b010100:begin // EQUAL
                    if(s1_operand_a == s1_operand_b) begin
                        result.data <= comparison_result;
                    end else begin
                        result.data <= 0;
                    end
                end
                'b101100:begin // NOT EQUAL
                    if(s1_operand_a != s1_operand_b) begin
                        result.data <= comparison_result;
                    end else begin
                        result.data <= 0;
                    end
                end
            endcase
            result.user <= s1_user;
            result.valid <= 1;
        end
    end

endmodule