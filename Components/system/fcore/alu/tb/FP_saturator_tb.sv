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

module FP_saturator_tb();


    reg pos_pos_test = 0;
    event positive_positive_sat;
    reg pos_neg_test = 0;
    event positive_negative_sat;
    reg neg_neg_test = 0;
    event negative_negative_sat;

    reg  clk, reset;

    //clock generation
    initial clk = 0; 
    always #0.5 clk = ~clk; 
    

    real operand;
    real saturation;
    real saturation2;
    real final_result;

    reg op_valid = 0;
    reg [fcore_types::REGISTER_ADDRESS_WIDTH-1:0] op_destination = 6;

    // the first saturator clamps the upper limit (satn), its result goes straight into the second one,
    // that clamps the lower limit (satp)
    fcore_types::register_operation operation, operation2;
    fcore_types::operation_result result, result2;

    always_comb begin
        operation = '0;
        operation.opcode = fcore_types::satn;
        operation.operand_a = $shortrealtobits(operand);
        operation.operand_b = $shortrealtobits(saturation);
        operation.destination = op_destination;
        operation.valid = op_valid;

        operation2 = '0;
        operation2.opcode = fcore_types::satp;
        operation2.operand_a = result.value;
        operation2.operand_b = $shortrealtobits(saturation2);
        operation2.destination = result.destination;
        operation2.valid = result.valid;
    end

    FP_saturator #(
        .DATA_WIDTH(32)
    ) UUT(
        .clock(clk),
        .reset(reset),
        .enable(1'b1),
        .operation(operation),
        .result(result)
    );


    FP_saturator #(
        .DATA_WIDTH(32)
    ) UUT2(
        .clock(clk),
        .reset(reset),
        .enable(1'b1),
        .operation(operation2),
        .result(result2)
    );


    assign final_result = $bitstoshortreal(result2.value);
    initial begin
        reset <=1'h1;
        #1 reset <=1'h0;
        //TESTS
        #5.5 reset <=1'h1;

        #10 ->positive_positive_sat;
        #4 pos_pos_test <= 1;
        #1000;
        disable positive_positive_gen;
        op_valid <= 0;
        #2 pos_pos_test <= 0;

        #1000 ->positive_negative_sat;
        #4 pos_neg_test <= 1;
        #1000;
        disable positive_negative_gen;
        op_valid <= 0;
        #2 pos_neg_test <= 0;

        #1000 ->negative_negative_sat;
        #4 neg_neg_test <= 1;
        #1000;
        disable negative_negative_gen;   
        op_valid <= 0;
        #2 neg_neg_test <= 0;



    end

    property pos_pos_assert;
        @(posedge clk) 
        disable iff (~pos_pos_test) result2.valid |-> (final_result >= 4.0) && (final_result <= 24.0);
    endproperty

    assert property (pos_pos_assert);

    initial begin : positive_positive_gen
        @(positive_positive_sat);
            saturation <= 24.0;
            saturation2 <= 4.0;
        forever begin
            operand <= ($random() % 1000)*0.0547;
            op_destination <= $urandom % 15;
            op_valid <= 1;
            #1;
        end
    end
    
    property pos_neg_assert;
        @(posedge clk) 
        disable iff (~pos_neg_test) result2.valid |-> (final_result >= -24.0) && (final_result <= 24.0);
    endproperty

    assert property (pos_neg_assert);

    initial begin : positive_negative_gen
        @(positive_negative_sat);
            saturation <= 24.0;
            saturation2 <= -24.0;
        forever begin
            operand <= ($random() % 1000)*0.0547;
            op_destination <= $urandom % 15;
            op_valid <= 1;
            #1;
        end
    end


    property neg_neg_assert;
        @(posedge clk) 
        disable iff (~neg_neg_test) result2.valid |-> (final_result >= -24.0) && (final_result <= -4.0);
    endproperty

    assert property (neg_neg_assert);

    initial begin : negative_negative_gen
        @(negative_negative_sat);
            saturation <= -4.0;
            saturation2 <= -24.0;
        forever begin
            operand <= ($random() % 1000)*0.0547;
            op_destination <= $urandom % 15;
            op_valid <= 1;
            #1;
        end
    end


endmodule
