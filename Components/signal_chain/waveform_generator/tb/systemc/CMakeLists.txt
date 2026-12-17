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

sctb_add_test(sine_core
    SOURCES sine_core_tb.cpp
    TOP sine_core_shim
    RTL ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/sine_lut.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/interpolating_enhancer.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/signal_scaler.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/sine_core.sv)

sctb_add_test(waveform_generator
    SOURCES waveform_generator_tb.cpp
    TOP waveform_generator_shim
    RTL
        ${SCTB_COMPONENTS}/system/axi_lite/skid_buffer/rtl/axil_skid_buffer.sv
        ${SCTB_COMPONENTS}/system/axi_lite/simple_register_cu/rtl/axil_simple_register_cu.sv
        ${SCTB_COMPONENTS}/system/axi_stream/fifo/rtl/axis_fifo.sv
        ${SCTB_COMPONENTS}/system/axi_stream/fifo/rtl/axis_fifo_xpm.sv
        ${SCTB_COMPONENTS}/system/axi_stream/mux/rtl/axi_stream_mux.sv
        ${SCTB_COMPONENTS}/system/axi_stream/combiner/rtl/axi_stream_combiner.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/sine_lut.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/interpolating_enhancer.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/signal_scaler.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/sine_core.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/square_core.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/triangle_core.sv
        ${SCTB_COMPONENTS}/signal_chain/waveform_generator/rtl/waveform_generator.sv)
