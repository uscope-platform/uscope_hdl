// Copyright 2021 University of Nottingham Ningbo China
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

module FP_saturator #(
    DATA_WIDTH = 32,
    SELCTION_DEST = 6
    ) (
    input wire clock,
    input wire reset,
    input wire enable,
    input fcore_types::register_operation operation,
    output fcore_types::operation_result result
);


    reg [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] destination;
    reg compare_result, saturation_in_progress, negative_compare;
    reg [fcore_types::OPCODE_WIDTH-1:0] s0_opcode;
    reg [DATA_WIDTH-1:0] op_a_pipeline;
    reg [DATA_WIDTH-1:0] op_b_pipeline; 
    always_ff@(posedge clock)begin
        if(~reset)begin
            destination <= 0;
            result.valid <= 0;
            result.value <= 0;
            result.destination <= 0;
            s0_opcode <= 0;
            compare_result <= 0;
            op_a_pipeline <= 0;
            op_b_pipeline <= 0;
            negative_compare <= 0;
        end else begin
            result.valid <= 0;
            saturation_in_progress <= 0;
            if(operation.valid & enable) begin
                destination <= operation.destination;
                saturation_in_progress <= 1;
                s0_opcode <= operation.opcode;
                op_a_pipeline <= operation.operand_a;
                op_b_pipeline <= operation.operand_b;
                compare_result <= $signed(operation.operand_a) > $signed(operation.operand_b);
                negative_compare <= operation.operand_a[DATA_WIDTH-1] & operation.operand_b[DATA_WIDTH-1];
            end
            if(saturation_in_progress)begin
                if(s0_opcode == fcore_types::satp)begin
                    if(negative_compare)begin
                        if(compare_result)begin
                            result.value <= op_a_pipeline; 
                        end else begin
                            result.value <= op_b_pipeline; 
                        end                    
                    end else begin
                        if(compare_result)begin
                            result.value <= op_b_pipeline; 
                        end else begin
                            result.value <= op_a_pipeline; 
                        end  
                    end
                    result.destination <= destination;
                    result.valid <= 1;
                end else begin
                    if(negative_compare)begin
                        if(compare_result)begin
                            result.value <= op_b_pipeline;
                        end else begin
                            result.value <= op_a_pipeline;
                        end    
                    end else begin
                        if(compare_result)begin
                            result.value <= op_a_pipeline;
                        end else begin
                            result.value <= op_b_pipeline;
                        end
                    end
                    result.destination <= destination;
                    result.valid <= 1;
                end
            end else begin
                result.valid <= 0;
            end
        end   
    end
        
endmodule
