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

module alu_results_combiner #(
    REGISTERED = 0
) (
    input wire clock,
    input wire reset,
    input fcore_types::operation_result add_result,
    input fcore_types::operation_result mul_result,
    input fcore_types::operation_result rec_result,
    input fcore_types::operation_result fti_result,
    input fcore_types::operation_result itf_result,
    input fcore_types::operation_result sat_result,
    input fcore_types::operation_result logic_result,
    input fcore_types::operation_result comparison_result,
    input fcore_types::operation_result load_result,
    input fcore_types::operation_result bitmanip_result,
    input fcore_types::operation_result abs_result,
    input fcore_types::operation_result csel_result,
    input fcore_types::operation_result logic_flag_result,
    output fcore_types::operation_result result,
    output fcore_types::operation_result flags_results
);

    generate
        if(REGISTERED) begin
            always_ff@(posedge clock) begin
                result <= '0;
                flags_results <= '0;
                if(add_result.valid) begin
                    result <= add_result;
                end else if (mul_result.valid) begin
                    result <= mul_result;
                end else if (rec_result.valid) begin
                    result <= rec_result;
                end else if (fti_result.valid) begin
                    result <= fti_result;
                end else if (itf_result.valid) begin
                    result <= itf_result;
                end else if (sat_result.valid) begin
                    result <= sat_result;
                end else if (logic_result.valid) begin
                    result <= logic_result;
                end else if (load_result.valid) begin
                    result <= load_result;
                end else if (bitmanip_result.valid) begin
                    result <= bitmanip_result;
                end else if (abs_result.valid) begin
                    result <= abs_result;
                end else if (csel_result.valid) begin
                    result <= csel_result;
                end

                if(logic_flag_result.valid) begin
                    flags_results <= logic_flag_result;
                end else if (comparison_result.valid) begin
                    flags_results <= comparison_result;
                end
            end

        end else begin
            // The compiler never completes two operations in the same cycle, so at most one of the results is valid and
            // there is no priority to resolve: the result is the OR of the valid ones, which is much shallower than a chain of ifs
            assign result.valid = add_result.valid | mul_result.valid | rec_result.valid | fti_result.valid | itf_result.valid |
                                  sat_result.valid | logic_result.valid | load_result.valid |
                                  bitmanip_result.valid | abs_result.valid | csel_result.valid;

            assign result.value = ({32{add_result.valid}} & add_result.value) |
                                  ({32{mul_result.valid}} & mul_result.value) |
                                  ({32{rec_result.valid}} & rec_result.value) |
                                  ({32{fti_result.valid}} & fti_result.value) |
                                  ({32{itf_result.valid}} & itf_result.value) |
                                  ({32{sat_result.valid}} & sat_result.value) |
                                  ({32{logic_result.valid}} & logic_result.value) |
                                  ({32{load_result.valid}} & load_result.value) |
                                  ({32{bitmanip_result.valid}} & bitmanip_result.value) |
                                  ({32{abs_result.valid}} & abs_result.value) |
                                  ({32{csel_result.valid}} & csel_result.value);

            assign result.destination = ({32{add_result.valid}} & add_result.destination) |
                                        ({32{mul_result.valid}} & mul_result.destination) |
                                        ({32{rec_result.valid}} & rec_result.destination) |
                                        ({32{fti_result.valid}} & fti_result.destination) |
                                        ({32{itf_result.valid}} & itf_result.destination) |
                                        ({32{sat_result.valid}} & sat_result.destination) |
                                        ({32{logic_result.valid}} & logic_result.destination) |
                                        ({32{load_result.valid}} & load_result.destination) |
                                        ({32{bitmanip_result.valid}} & bitmanip_result.destination) |
                                        ({32{abs_result.valid}} & abs_result.destination) |
                                        ({32{csel_result.valid}} & csel_result.destination);

            assign flags_results.valid = logic_flag_result.valid | comparison_result.valid;

            assign flags_results.value = ({32{comparison_result.valid}} & comparison_result.value) |
                                         ({32{logic_flag_result.valid}} & logic_flag_result.value);

            assign flags_results.destination = ({32{comparison_result.valid}} & comparison_result.destination) |
                                               ({32{logic_flag_result.valid}} & logic_flag_result.destination);
        end
    endgenerate

    // Assert that no two valid signals are high at the same time

    wire [10:0] valid_vec;

    assign valid_vec = {
        add_result.valid,
        mul_result.valid,
        rec_result.valid,
        fti_result.valid,
        itf_result.valid,
        sat_result.valid,
        logic_result.valid,
        load_result.valid,
        bitmanip_result.valid,
        abs_result.valid,
        csel_result.valid
    };
    wire [1:0] flag_valid_vec;

    assign flag_valid_vec = {
        logic_flag_result.valid,
        comparison_result.valid
    };

    assert_no_valid_collision: assert property (
        @(posedge clock)
        disable iff (!reset)
        $onehot0(valid_vec)
    ) else begin
        $display("---------------------------------------------------------------------------------------------------------");
        $display( "ALU result collision: multiple valid signals asserted: %b", valid_vec);

            if (add_result.valid)        $display("  --> add_result        destination=0x%0h", add_result.destination);
            if (mul_result.valid)        $display("  --> mul_result        destination=0x%0h", mul_result.destination);
            if (rec_result.valid)        $display("  --> rec_result        destination=0x%0h", rec_result.destination);
            if (fti_result.valid)        $display("  --> fti_result        destination=0x%0h", fti_result.destination);
            if (itf_result.valid)        $display("  --> itf_result        destination=0x%0h", itf_result.destination);
            if (sat_result.valid)        $display("  --> sat_result        destination=0x%0h", sat_result.destination);
            if (logic_result.valid)      $display("  --> logic_result      destination=0x%0h", logic_result.destination);
            if (load_result.valid)       $display("  --> load_result       destination=0x%0h", load_result.destination);
            if (bitmanip_result.valid)   $display("  --> bitmanip_result   destination=0x%0h", bitmanip_result.destination);
            if (abs_result.valid)        $display("  --> abs_result        destination=0x%0h", abs_result.destination);
            if (csel_result.valid)       $display("  --> csel_result       destination=0x%0h", csel_result.destination);
        $display("---------------------------------------------------------------------------------------------------------");
    end

    assert_no_flag_collision: assert property (
        @(posedge clock)
        disable iff (!reset)
        $onehot0(flag_valid_vec)
    ) else begin
        $display("---------------------------------------------------------------------------------------------------------");
        $display( "FLAG result collision: multiple valid signals asserted: %b", flag_valid_vec);

            if (logic_flag_result.valid)        $display("  --> logic_flag_results");
            if (comparison_result.valid)        $display("  --> comparison_result");
            $display("---------------------------------------------------------------------------------------------------------");
    end

endmodule
