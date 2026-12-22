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
import fcore_isa::*;

module fCore_FP_ALU #(
    parameter DATAPATH_WIDTH =32,
    PIPELINE_DEPTH=5,
    REGISTER_ADDR_WIDTH = 8,
    RECIPROCAL_PRESENT=0,
    BITMANIP_IMPLEMENTED = 0,
    LOGIC_IMPLEMENTED = 0,
    CONDITIONAL_SELECT_IMPLEMENTED = 1,
    EXACT_ROUNDING = 1,
    string FP_IMPLEMENTATION = "IP"
)(
    input wire clock,
    input wire reset,
    input wire [fcore_types::OPCODE_WIDTH-1:0] opcode,
    input fcore_types::flag_operation flag_operation,
    axi_stream.slave operand_a,
    axi_stream.slave operand_b,
    axi_stream.slave operation,
    axi_stream.master result,
    axi_stream.master flags_results
);


    reg [fcore_types::OPCODE_WIDTH-1:0] opcode_del = 0;

    always_ff@(posedge clock) begin
        opcode_del <= opcode;
    end
    
    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) add_result();
    
    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) reciprocal_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) mul_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) fti_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) itf_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) logic_result();
 
    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) comparison_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) saturation_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) ldc_operand_a();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) bitmanip_result();

    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) abs_result();
 
    axi_stream #(
        .USER_WIDTH(fcore_types::REGISTER_ADDRESS_WIDTH)
    ) csel_result();

    axi_stream logic_flag_result();
 

    wire add_enable;
    assign add_enable = (opcode_del == fcore_isa::ADD | opcode_del == fcore_isa::SUB);
    wire rec_enable;
    assign rec_enable = (opcode_del == fcore_isa::REC);
    wire mul_enable;
    assign mul_enable = (opcode_del == fcore_isa::MUL);
    wire fti_enable;
    assign fti_enable = (opcode_del == fcore_isa::FTI);
    wire itf_enable;
    assign itf_enable = (opcode_del == fcore_isa::ITF);
    wire ldc_enable;
    assign ldc_enable = (opcode_del == fcore_isa::LDC);
    wire abs_enable;
    assign abs_enable = (opcode_del == fcore_isa::ABS);
    wire csel_enable;
    assign csel_enable = (opcode_del == fcore_isa::CSEL);
    wire logic_enable;
    assign logic_enable = (opcode_del == fcore_isa::LAND | opcode_del == fcore_isa::LOR | opcode_del == fcore_isa::LXOR | opcode_del == fcore_isa::LNOT | opcode_del == fcore_isa::LFLAG);
    wire bitmanip_enable;
    assign bitmanip_enable =  opcode_del == fcore_isa::POPCNT| opcode_del == fcore_isa::BSET | opcode_del == fcore_isa::BSEL;
    wire sat_enable;
    assign sat_enable = opcode_del == fcore_isa::SATN | opcode_del == fcore_isa::SATP;
    wire compare_enable;
    assign compare_enable = opcode_del == fcore_isa::BGT | opcode_del == fcore_isa::BLE | opcode_del == fcore_isa::BEQ | opcode_del == fcore_isa::BNE;

        fcore_adder_ip #(
                .FP_IMPLEMENTATION(FP_IMPLEMENTATION)
        ) adder (
            .clock(clock),
            .reset(reset),
            .enable(add_enable),
            .operand_a(operand_a),
            .operand_b(operand_b),
            .operation(operation),
            .result(add_result)
        );

        fcore_itf_ip #(
                .FP_IMPLEMENTATION(FP_IMPLEMENTATION)
        ) itf (
            .clock(clock),
            .reset(reset),
            .enable(itf_enable),
            .operand_a(operand_a),
            .result(itf_result)
        );


        fcore_fti_ip #(
                .FP_IMPLEMENTATION(FP_IMPLEMENTATION)
        ) fti (
            .clock(clock),
            .reset(reset),
            .enable(fti_enable),
            .operand_a(operand_b),
            .result(fti_result)
        );

        fcore_multiplier_ip #(
                .FP_IMPLEMENTATION(FP_IMPLEMENTATION),
                .FLUSH_DENORMALS(1)
        ) multiplier (
            .clock(clock),
            .reset(reset),
            .enable(mul_enable),
            .operand_a(operand_a),
            .operand_b(operand_b),
            .result(mul_result)
        );


    generate 
        if(RECIPROCAL_PRESENT==1)begin
            fcore_reciprocal_ip #(
                .FP_IMPLEMENTATION(FP_IMPLEMENTATION),
                .EXACT_ROUNDING(EXACT_ROUNDING),
                .FLUSH_DENORMALS(1)
            ) reciprocal (
                .clock(clock),
                .reset(reset),
                .enable(rec_enable),
                .operand_a(operand_a),
                .result(reciprocal_result)
            );
        end else begin
            assign reciprocal_result.valid = 0;
            assign reciprocal_result.data = 0;
            assign reciprocal_result.user = 0;
            assign reciprocal_result.dest = 0;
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
        .load_result(ldc_operand_a),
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
        abs_result.user <= 0;
        abs_result.data <= 0;
        if(operand_a.valid & abs_enable)begin
            case(operation.data)
                4:begin
                    abs_result.valid <= 1;
                    abs_result.user <= operand_a.user;
                    abs_result.data <= {0, operand_a.data[30:0]};  
                end
            endcase
        end
    end


    ////////////////////////////////////////////////
    //              ABSOLUTE VALUE                //
    ////////////////////////////////////////////////
    
    generate
        if(CONDITIONAL_SELECT_IMPLEMENTED==1)begin
            always_ff@(posedge clock) begin
                csel_result.valid <= 0;
                csel_result.user <= 0;
                csel_result.data <= 0;
                if(operand_a.valid & csel_enable)begin
                    csel_result.valid <= 1;
                    csel_result.user <= operand_a.user;
                    csel_result.data <= flag_operation.operand_a ? operand_a.data : operand_b.data;
                end
            end

        end else begin
            assign csel_result.valid = 0;
            assign csel_result.data = 0;
            assign csel_result.user = 0;
            assign csel_result.dest = 0;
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
                .operand_a(operand_a),
                .operand_b(operand_b),
                .operation(operation),
                .result(logic_result),
                .flag_result(logic_flag_result)
            );
        end else begin
            assign logic_result.valid = 0;
            assign logic_result.data = 0;
            assign logic_result.user = 0;
            assign logic_result.dest = 0;
            assign logic_flag_result.valid = 0;
            assign logic_flag_result.data = 0;
            assign logic_flag_result.user = 0;
            assign logic_flag_result.dest = 0;
            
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
                .operand_a(operand_a),
                .operand_b(operand_b),
                .flag_in(flag_operation.operand_a),
                .operation(operation),
                .result(bitmanip_result)
            );
        end else begin
            // an undriven valid is X, and the combiner ORs all of them: the result valid would be X forever
            assign bitmanip_result.valid = 0;
            assign bitmanip_result.data = 0;
            assign bitmanip_result.user = 0;
            assign bitmanip_result.dest = 0;
        end
    endgenerate


    ////////////////////////////////////////////////
    //                  SATURATION                //
    ////////////////////////////////////////////////

    FP_saturator #(
        .DATA_WIDTH(32),
        .SELCTION_DEST(0)
    ) saturator(
        .clock(clock),
        .reset(reset),
        .enable(sat_enable),
        .operand_a(operand_a.data),
        .operand_b(operand_b.data),
        .operation(operation),
        .result(saturation_result)
    );

    ////////////////////////////////////////////////
    //                  COMPARISON                //
    ////////////////////////////////////////////////

    fCore_compare_unit compare_unit(
        .clock(clock),
        .reset(reset),
        .enable(compare_enable),
        .operand_a(operand_a),
        .operand_b(operand_b),
        .operation(operation),
        .result(comparison_result)
    );

    ////////////////////////////////////////////////
    //                    LDC                     //
    ////////////////////////////////////////////////
    always_ff@(posedge clock) begin
        ldc_operand_a.valid <= operand_a.valid & ldc_enable;
        ldc_operand_a.data <= operand_a.dest;
        ldc_operand_a.dest <= operand_a.user;
    end

endmodule