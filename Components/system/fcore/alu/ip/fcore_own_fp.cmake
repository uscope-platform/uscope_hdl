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

# fCore with its own floating point units instead of the Xilinx IP, where there is one: fp_itf, fp_fti, fp_add and fp_mul. Off by default,
#   cmake -S <repository> -B build -DFCORE_OWN_FP=ON
# defines FCORE_OWN_FP for the wrappers in this folder. Vivado needs the same define to build them
option(FCORE_OWN_FP "fCore with its own floating point units, where there is one, instead of the Xilinx IP" OFF)

set(FCORE_OWN_FP_RTL)
set(FCORE_OWN_FP_VERILATOR_ARGS)
if(FCORE_OWN_FP)
    set(FCORE_OWN_FP_RTL
        ${SCTB_COMPONENTS}/system/floating_point_ip/itf/rtl/itf_rounding_engine.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/itf/rtl/fp_itf.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/fti/rtl/fti_rounding_engine.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/fti/rtl/fp_fti.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/adder/rtl/fp_add.sv
        ${SCTB_COMPONENTS}/system/floating_point_ip/multiplier/rtl/fp_mul.sv)
    set(FCORE_OWN_FP_VERILATOR_ARGS -DFCORE_OWN_FP -I${SCTB_COMPONENTS}/Common)
endif()
