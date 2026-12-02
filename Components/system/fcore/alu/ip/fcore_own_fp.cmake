# Copyright 2026 Filippo Savi
# Author: Filippo Savi <filssavi@gmail.com>
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# fCore is built on its own floating point units instead of the Xilinx IP: fp_itf, fp_fti, fp_add, fp_mul and fp_reciprocal.
# FCORE_OWN_FP is defined for the wrappers in this folder, Vivado needs the same define to build them with these units
set(FCORE_OWN_FP_RTL
    ${SCTB_COMPONENTS}/system/floating_point_ip/itf/rtl/itf_rounding_engine.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/itf/rtl/fp_itf.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/fti/rtl/fti_rounding_engine.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/fti/rtl/fp_fti.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/adder/rtl/fp_add.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/multiplier/rtl/fp_mul.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/reciprocal/rtl/fp_reciprocal.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/reciprocal/rtl/reciprocal_rom.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/reciprocal/rtl/newton_raphson_iteration.sv)
set(FCORE_OWN_FP_VERILATOR_ARGS -DFCORE_OWN_FP -I${SCTB_COMPONENTS}/Common)
