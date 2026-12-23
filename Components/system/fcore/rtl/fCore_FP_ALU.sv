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

module fCore_FP_ALU #(
    parameter DATAPATH_WIDTH =32,
    PIPELINE_DEPTH=5,
    REGISTER_ADDR_WIDTH = 8,
    RECIPROCAL_PRESENT=0,
    BITMANIP_IMPLEMENTED = 0,
    LOGIC_IMPLEMENTED = 0,
    CONDITIONAL_SELECT_IMPLEMENTED = 1,
    EXACT_ROUNDING = 1
)(
    input wire clock,
    input wire reset,
    input fcore_types::flag_operation flag_operation,
    input fcore_types::register_operation register_operation,
    output fcore_types::operation_result result,
    output fcore_types::operation_result flags_results
);


    
    fcore_types::operation_result add_result, reciprocal_result, mul_result, fti_result,
        itf_result, abs_result, csel_result, load_result, logic_result,
        bitmanip_result, saturation_result, comparison_result;

    fcore_types::operation_result logic_flag_result;
 

    wire add_enable;
    assign add_enable = (register_operation.opcode == fcore_types::add | register_operation.opcode == fcore_types::sub);
    wire rec_enable;
    assign rec_enable = (register_operation.opcode == fcore_types::rec);
    wire mul_enable;
    assign mul_enable = (register_operation.opcode == fcore_types::mul);
    wire fti_enable;
    assign fti_enable = (register_operation.opcode == fcore_types::fti);
    wire itf_enable;
    assign itf_enable = (register_operation.opcode == fcore_types::itf);
    wire ldc_enable;
    assign ldc_enable = (register_operation.opcode == fcore_types::ldc);
    wire abs_enable;
    assign abs_enable = (register_operation.opcode == fcore_types::abs);
    wire csel_enable;
    assign csel_enable = (register_operation.opcode == fcore_types::csel);
    wire logic_enable;
    assign logic_enable = (register_operation.opcode == fcore_types::land | register_operation.opcode == fcore_types::lor | register_operation.opcode == fcore_types::lxor | register_operation.opcode == fcore_types::lnot | register_operation.opcode == fcore_types::lflag);
    wire bitmanip_enable;
    assign bitmanip_enable =  register_operation.opcode == fcore_types::popcnt| register_operation.opcode == fcore_types::bset | register_operation.opcode == fcore_types::bsel;
    wire sat_enable;
    assign sat_enable = register_operation.opcode == fcore_types::satn | register_operation.opcode == fcore_types::satp;
    wire compare_enable;
    assign compare_enable = register_operation.opcode == fcore_types::bgt | register_operation.opcode == fcore_types::ble | register_operation.opcode == fcore_types::beq | register_operation.opcode == fcore_types::bne;

        fp_add adder (
            .clock(clock),
            .enable(add_enable),
            .in_a(register_operation.operand_a),
            .in_b(register_operation.operand_b),
            .destination(register_operation.destination),
            .operation(register_operation.opcode == fcore_types::sub),
            .result(add_result)
        );

        fcore_itf #(
            .INPUT_WIDTH(32)
        ) itf (
            .clock(clock),
            .reset(reset),
            .enable(itf_enable),
            .in(register_operation.operand_a),
            .destination(register_operation.destination),
            .result(itf_result)
        );

        fp_fti fti (
            .clock(clock),
            .enable(fti_enable),
            .in(register_operation.operand_a),
            .destination(register_operation.destination),
            .result(fti_result)
        );

        fp_mul #(
            .FLUSH_DENORMALS(1)
        ) multiplier (
            .clock(clock),
            .enable(mul_enable),
            .in_a(register_operation.operand_a),
            .in_b(register_operation.operand_b),
            .destination(register_operation.destination),
            .result(mul_result)
        );

    generate 
        if(RECIPROCAL_PRESENT==1)begin
            fp_reciprocal #(
                .FLUSH_DENORMALS(1),
                .EXACT_ROUNDING(EXACT_ROUNDING)
            ) reciprocal (
                .clock(clock),
                .enable(rec_enable),
                .in(register_operation.operand_a),
                .destination(register_operation.destination),
                .result(reciprocal_result)
            );
        end else begin
            assign reciprocal_result.valid = 0;
            assign reciprocal_result.value = 0;
            assign reciprocal_result.destination = 0;
        end
        
    endgenerate  



    alu_results_combiner #(
        .REGISTERED(0)
    )combiner (
        .clock(clock),
        .reset(reset),
        .add_result(add_result),
        .mul_result(mul_result),
        .rec_result(reciprocal_result),
        .fti_result(fti_result),
        .itf_result(itf_result),
        .sat_result(saturation_result),
        .logic_result(logic_result),
        .load_result(load_result),
        .bitmanip_result(bitmanip_result),
        .abs_result(abs_result),
        .csel_result(csel_result),
        .result(result),
        .comparison_result(comparison_result),
        .logic_flag_result(logic_flag_result),
        .flags_results(flags_results)
    );

 
 
    ////////////////////////////////////////////////
    //              ABSOLUTE VALUE                //
    ////////////////////////////////////////////////
    
    always_ff@(posedge clock) begin
        abs_result.valid <= 0;
        abs_result.destination <= 0;
        abs_result.value <= 0;
        if(register_operation.valid & abs_enable)begin
            abs_result.valid <= 1;
            abs_result.destination <= register_operation.destination;
            abs_result.value <= {1'b0, register_operation.operand_a[30:0]};  
        end
    end


    ////////////////////////////////////////////////
    //          CONDITIONAL SELECTION             //
    ////////////////////////////////////////////////
    
    generate
        if(CONDITIONAL_SELECT_IMPLEMENTED==1)begin
            always_ff@(posedge clock) begin
                csel_result.valid <= 0;
                csel_result.destination <= 0;
                csel_result.value <= 0;
                if(register_operation.valid & csel_enable)begin
                    csel_result.valid <= 1;
                    csel_result.destination <= register_operation.destination;
                    csel_result.value <= flag_operation.operand_a ? register_operation.operand_a : register_operation.operand_b;
                end
            end

        end else begin
            assign csel_result.valid = 0;
            assign csel_result.value = 0;
            assign csel_result.destination = 0;
        end
    endgenerate

    ////////////////////////////////////////////////
    //                   LOGIC                    //
    ////////////////////////////////////////////////
    generate
        if(LOGIC_IMPLEMENTED==1 || CONDITIONAL_SELECT_IMPLEMENTED==1)begin
            fCore_logic_unit logic_engine (
                .clock(clock),
                .reset(reset),
                .enable(logic_enable),
                .flag_operation(flag_operation),
                .operation(register_operation),
                .result(logic_result),
                .flag_result(logic_flag_result)
            );
        end else begin
            assign logic_result.valid = 0;
            assign logic_result.value = 0;
            assign logic_result.destination = 0;
        
            assign logic_flag_result.valid = 0;
            assign logic_flag_result.value = 0;
            assign logic_flag_result.destination = 0;
            
        end
    endgenerate
    ////////////////////////////////////////////////
    //                  BITMANIP                  //
    ////////////////////////////////////////////////
    
    generate
        if(BITMANIP_IMPLEMENTED==1)begin
            fCore_bitmanip_unit  bitmanip_engine (
                .clock(clock),
                .reset(reset),
                .enable(bitmanip_enable),
                .flag_in(flag_operation.operand_a),
                .operation(register_operation),
                .result(bitmanip_result)
            );
        end else begin
            // an undriven valid is X, and the combiner ORs all of them: the result valid would be X forever
            assign bitmanip_result.valid = 0;
            assign bitmanip_result.value = 0;
            assign bitmanip_result.destination = 0;
        end
    endgenerate


    ////////////////////////////////////////////////
    //                  SATURATION                //
    ////////////////////////////////////////////////

    FP_saturator #(
        .DATA_WIDTH(32)
    ) saturator(
        .clock(clock),
        .reset(reset),
        .enable(sat_enable),
        .operation(register_operation),
        .result(saturation_result)
    );

    ////////////////////////////////////////////////
    //                  COMPARISON                //
    ////////////////////////////////////////////////

    fCore_compare_unit compare_unit(
        .clock(clock),
        .reset(reset),
        .enable(compare_enable),
        .operation(register_operation),
        .result(comparison_result)
    );

    ////////////////////////////////////////////////
    //                    LDC                     //
    ////////////////////////////////////////////////
    always_ff@(posedge clock) begin
        load_result.valid <= register_operation.valid & ldc_enable;
        load_result.value <= register_operation.load_constant;
        load_result.destination <= register_operation.destination;
    end

endmodule