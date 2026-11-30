//  Copyright 2026 University of Nottingham
//  Author: Filippo Savi <filssavi@gmail.com>
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.

#include "sctb/bench.hpp"

#include "sctb/report.hpp"
#include "sctb/run.hpp"

namespace sctb {

    detail::startup::startup() {
        init();
    }

    bench::bench(int argc, char *argv[], std::initializer_list<help_entry> arguments) :
        opts(argc, argv, arguments), clk("clock"), reset("reset"), waveform(opts, clk) {
        waveform.add("reset", reset);
    }

    void bench::reset_dut(int64_t cycles, int64_t settle) {
        reset_sequence(reset, clk, cycles);
        if(settle > 0) clk.wait_cycles(settle);
    }

    void bench::wait_for_checks(int64_t max_cycles) {
        const auto pending = [this] {
            for(const checker *check : checks) if(check->get_pending() != 0) return true;
            return false;
        };
        for(int64_t cycle = 0; cycle < max_cycles && pending(); cycle++) clk.wait_cycles(1);
    }

    void bench::end_test(int64_t drain_cycles) {
        wait_for_checks(drain_cycles);
        for(checker *check : checks) check->finish();
        if(!coverage.empty()) coverage.report();
        auto &report = reporter::instance();
        for(const checker *check : checks) {
            report.info(format("[%s] %lld checked", check->get_name().c_str(), static_cast<long long>(check->get_checked())));
        }
        sctb::finish();
    }

    const sc_module &bench::device() const {
        if(device_module == nullptr) SC_REPORT_FATAL("sctb", "the bench has no device, it is only set by testbench<Model>");
        return *device_module;
    }

}
