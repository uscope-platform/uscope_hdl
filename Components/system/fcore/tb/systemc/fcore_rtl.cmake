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

# The RTL of fCore and what it uses, for the testbenches of the core. fCore_ISA.sv has the package of the opcodes and the
# debug interface, which the rest of the core uses, so it goes first
set(FCORE_RTL
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_ISA.sv
    ${SCTB_COMPONENTS}/Common/DP_RAM.sv
    ${SCTB_COMPONENTS}/system/axi_lite/skid_buffer/rtl/axil_skid_buffer.sv
    ${SCTB_COMPONENTS}/system/axi_lite/external_registers_cu/rtl/axil_external_registers_cu.sv
    ${SCTB_COMPONENTS}/system/axi_stream/fifo/rtl/axis_fifo.sv
    ${SCTB_COMPONENTS}/system/axi_stream/fifo/rtl/axis_fifo_xpm.sv
    ${SCTB_COMPONENTS}/system/axi_stream/register_slice/rtl/register_slice.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/fp32_to_fp64/rtl/fp_fp32_to_fp64.sv
    ${SCTB_COMPONENTS}/system/floating_point_ip/fp64_to_fp32/rtl/fp_fp64_to_fp32.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/ip/fcore_adder_ip.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/ip/fcore_multiplier_ip.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/ip/fcore_reciprocal_ip.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/ip/fcore_itf_ip.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/ip/fcore_fti_ip.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/rtl/FP_saturator.sv
    ${SCTB_COMPONENTS}/system/fcore/alu/rtl/alu_results_combiner.sv
    ${SCTB_COMPONENTS}/system/fcore/istore/rtl/fCore_Istore.sv
    ${SCTB_COMPONENTS}/system/fcore/istore/rtl/istore_axi_interface.sv
    ${SCTB_COMPONENTS}/system/fcore/istore/rtl/istore_memory.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_ControlUnit.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_decoder.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_pipeline_tracker.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_FP_ALU.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_bitmanip_unit.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_compare_unit.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_logic_unit.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_registerFile.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_dma_endpoint.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fcore_common_io.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_efi_memory_handler.sv
    ${SCTB_COMPONENTS}/system/fcore/rtl/fCore_tracer.sv
)

# the floating point units of the core, the Xilinx IP or fCore's own: FCORE_OWN_FP, and the arguments Verilator needs for
# them in FCORE_VERILATOR_ARGS
include(${CMAKE_CURRENT_LIST_DIR}/../../alu/ip/fcore_own_fp.cmake)
list(APPEND FCORE_RTL ${FCORE_OWN_FP_RTL})
set(FCORE_VERILATOR_ARGS ${FCORE_OWN_FP_VERILATOR_ARGS})
