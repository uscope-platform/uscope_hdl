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
    axi_stream.slave add_result,
    axi_stream.slave mul_result,
    axi_stream.slave rec_result,
    axi_stream.slave fti_result,
    axi_stream.slave itf_result,
    axi_stream.slave sat_result,
    axi_stream.slave logic_result,
    axi_stream.slave comparison_result,
    axi_stream.slave load_result,
    axi_stream.slave bitmanip_result,
    axi_stream.slave abs_result,
    axi_stream.slave csel_result,
    axi_stream.master result,
    axi_stream.master flags_results,
    axi_stream.slave logic_flag_result
);
    // the ALU is never held back: the units that stop their pipeline when ready is low need it high
    assign add_result.ready = 1'b1;
    assign mul_result.ready = 1'b1;
    assign rec_result.ready = 1'b1;
    assign fti_result.ready = 1'b1;
    assign itf_result.ready = 1'b1;
    assign sat_result.ready = 1'b1;
    assign logic_result.ready = 1'b1;
    assign logic_flag_result.ready = 1'b1;
    assign comparison_result.ready = 1'b1;
    assign load_result.ready = 1'b1;
    assign bitmanip_result.ready = 1'b1;
    assign abs_result.ready = 1'b1;
    assign csel_result.ready = 1'b1;


    generate
        if(REGISTERED) begin
            always_ff@(posedge clock) begin
                result.valid <= 0;
                result.user <= 0;
                result.data <= 0;
                flags_results.valid <= 0;
                flags_results.user <= 0;
                flags_results.data <= 0;
                if(add_result.valid) begin
                    result.valid <= add_result.valid;
                    result.user <= 0;
                    result.data <= add_result.data;
                    result.dest <= add_result.user;
                end else if (mul_result.valid) begin
                    result.valid <= mul_result.valid;
                    result.user <= 0;
                    result.data <= mul_result.data;
                    result.dest <= mul_result.user;
                end else if (rec_result.valid) begin
                    result.valid <= rec_result.valid;
                    result.user <= 0;
                    result.data <= rec_result.data;
                    result.dest <= rec_result.user;
                end else if (fti_result.valid) begin
                    result.valid <= fti_result.valid;
                    result.user <= 0;
                    result.data <= fti_result.data;
                    result.dest <= fti_result.user;
                end else if (itf_result.valid) begin
                    result.valid <= itf_result.valid;
                    result.user <= 0;
                    result.data <= itf_result.data;
                    result.dest <= itf_result.user;
                end else if (sat_result.valid) begin
                    result.valid <= sat_result.valid;
                    result.user <= 0;
                    result.data <= sat_result.data;
                    result.dest <= sat_result.user;
                end else if (logic_result.valid) begin
                    result.valid <= logic_result.valid;
                    result.user <= 0;
                    result.data <= logic_result.data;
                    result.dest <= logic_result.user;
                end else if(logic_flag_result.valid) begin
                    flags_results.valid <= logic_flag_result.valid;
                    flags_results.user <= 0;
                    flags_results.dest <= logic_flag_result.dest;
                    flags_results.data <= logic_flag_result.data;
                end else if (comparison_result.valid) begin
                    flags_results.valid <= comparison_result.valid;
                    flags_results.user <= 0;
                    flags_results.dest <= comparison_result.dest;
                    flags_results.data <= comparison_result.data;
                end else if (load_result.valid) begin
                    result.valid <= load_result.valid;
                    result.user <= 0;
                    result.data <= load_result.data;
                    result.dest <= load_result.dest;
                end else if (bitmanip_result.valid) begin
                    result.valid <= bitmanip_result.valid;
                    result.user <= 0;
                    result.data <= bitmanip_result.data;
                    result.dest <= bitmanip_result.user;
                end else if (abs_result.valid) begin
                    result.valid <= abs_result.valid;
                    result.user <= 0;
                    result.data <= abs_result.data;
                    result.dest <= abs_result.user;
                end else if (csel_result.valid) begin
                    result.valid <= csel_result.valid;
                    result.user <= 0;
                    result.data <= csel_result.data;
                    result.dest <= csel_result.user;
                end
            end

        end else begin
            // The compiler never completes two operations in the same cycle, so at most one of the results is valid and
            // there is no priority to resolve: the result is the OR of the valid ones, which is much shallower than a chain of ifs
            assign result.valid = add_result.valid | mul_result.valid | rec_result.valid | fti_result.valid | itf_result.valid |
                                  sat_result.valid | logic_result.valid | load_result.valid |
                                  bitmanip_result.valid | abs_result.valid | csel_result.valid;

            assign result.user = 0;

            assign flags_results.valid = logic_flag_result.valid | comparison_result.valid;
            assign flags_results.user = 0;
            assign flags_results.dest = ({32{comparison_result.valid}} & comparison_result.dest) |
                                        ({32{logic_flag_result.valid}} & logic_flag_result.dest);

            assign flags_results.data = (comparison_result.data & comparison_result.valid) |
                                        (logic_flag_result.data & logic_flag_result.valid);

            assign result.data = ({32{add_result.valid}} & add_result.data) |
                                 ({32{mul_result.valid}} & mul_result.data) |
                                 ({32{rec_result.valid}} & rec_result.data) |
                                 ({32{fti_result.valid}} & fti_result.data) |
                                 ({32{itf_result.valid}} & itf_result.data) |
                                 ({32{sat_result.valid}} & sat_result.data) |
                                 ({32{logic_result.valid}} & logic_result.data) |
                                 ({32{load_result.valid}} & load_result.data) |
                                 ({32{bitmanip_result.valid}} & bitmanip_result.data) |
                                 ({32{abs_result.valid}} & abs_result.data) |
                                 ({32{csel_result.valid}} & csel_result.data);

            // the register the result goes to is the user of the operation, the load has it in its dest
            assign result.dest = ({32{add_result.valid}} & add_result.user) |
                                 ({32{mul_result.valid}} & mul_result.user) |
                                 ({32{rec_result.valid}} & rec_result.user) |
                                 ({32{fti_result.valid}} & fti_result.user) |
                                 ({32{itf_result.valid}} & itf_result.user) |
                                 ({32{sat_result.valid}} & sat_result.user) |
                                 ({32{logic_result.valid}} & logic_result.user) |
                                 ({32{load_result.valid}} & load_result.dest) |
                                 ({32{bitmanip_result.valid}} & bitmanip_result.user) |
                                 ({32{abs_result.valid}} & abs_result.user) |
                                 ({32{csel_result.valid}} & csel_result.user);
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

            if (add_result.valid)        $display("  --> add_result        user=0x%0h", add_result.user);
            if (mul_result.valid)        $display("  --> mul_result        user=0x%0h", mul_result.user);
            if (rec_result.valid)        $display("  --> rec_result        user=0x%0h", rec_result.user);
            if (fti_result.valid)        $display("  --> fti_result        user=0x%0h", fti_result.user);
            if (itf_result.valid)        $display("  --> itf_result        user=0x%0h", itf_result.user);
            if (sat_result.valid)        $display("  --> sat_result        user=0x%0h", sat_result.user);
            if (logic_result.valid)      $display("  --> logic_result      user=0x%0h", logic_result.user);
            if (comparison_result.valid) $display("  --> comparison_result user=0x%0h", comparison_result.user);
            if (load_result.valid)       $display("  --> load_result       user=0x%0h", load_result.user);
            if (bitmanip_result.valid)   $display("  --> bitmanip_result   user=0x%0h", bitmanip_result.user);
            if (abs_result.valid)        $display("  --> abs_result        user=0x%0h", abs_result.user);
            if (csel_result.valid)       $display("  --> csel_result       user=0x%0h", csel_result.user);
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
