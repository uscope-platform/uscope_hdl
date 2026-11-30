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

#ifndef SCTB_SCOREBOARD_HPP
#define SCTB_SCOREBOARD_HPP

#include <systemc.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <deque>
#include <functional>
#include <string>

#include "sctb/bench.hpp"
#include "sctb/checker.hpp"
#include "sctb/report.hpp"

namespace sctb {

    /// Checks that what comes out of a device is what the reference model said would come out. The beats are
    /// matched in order. The latency is measured on the way, from the time a beat is expected (when its input
    /// went in) to the time it is observed (when it came out)
    /// The beat is whatever the test compares: a transfer of a stream, a transaction of a bus, a packet. The scoreboard
    /// only stores it and hands it to the comparison, it does not look inside, so any copyable type works and nothing
    /// has to be instantiated for it
    template<typename beat_type>
    class scoreboard : public checker {
    public:
        /// Returns an empty string when the beats match, otherwise what differs. The third argument is the tag given
        /// to expect(), which the scoreboard carries through and never looks at
        using compare_function = std::function<std::string(const beat_type &expected, const beat_type &actual, uint64_t tag)>;

        /// The comparison of a test that has nothing to say about the input: it is not given the tag
        using compare_function_without_tag = std::function<std::string(const beat_type &expected, const beat_type &actual)>;

        /// The clock period is the one of the bench, and the scoreboard registers with it, so bench::end_test() drains
        /// and finishes it. The comparison is a function, with or without the tag, or an object and a member function
        /// of it, with or without the tag
        template<typename... compare_type>
        scoreboard(bench &tb, const std::string &name, compare_type &&... compare_beats) :
            scoreboard(name, std::forward<compare_type>(compare_beats)..., tb.clk.get_period()) {
            tb.add_checker(*this);
        }
        // the bench keeps the address of the scoreboard
        scoreboard(const scoreboard &) = delete;
        scoreboard &operator=(const scoreboard &) = delete;

        /// Hands the scoreboard what an endpoint or a monitor of a stream sees, for example an axis_sink
        template<typename source_type>
        scoreboard &watch(source_type &source) {
            source.add_listener(*this, &scoreboard::observe);
            return *this;
        }

        /// The tag is opaque to the scoreboard: it stores it with the expected beat and gives it back to the
        /// comparison unchanged. It is whatever the test needs to report, for example the input that produced the beat
        void expect(const beat_type &beat, uint64_t tag = 0) {waiting.push_back({beat, tag, sc_time_stamp()});}

        void observe(const beat_type &beat) {
            auto &report = reporter::instance();
            if(waiting.empty()) {
                report.error(format("[%s] a result came out while none was expected", name.c_str()));
                return;
            }
            const waiting_beat expected = waiting.front();
            waiting.pop_front();
            checked++;

            const std::string mismatch = compare(expected.beat, beat, expected.tag);
            if(!mismatch.empty()) report.error(format("[%s] result %lld, at %s: %s", name.c_str(), static_cast<long long>(checked), sc_time_stamp().to_string().c_str(), mismatch.c_str()));

            const int64_t latency = std::llround((sc_time_stamp() - expected.time) / clock_period);
            min_latency = std::min(min_latency, latency);
            max_latency = std::max(max_latency, latency);
        }

        /// To be called when the test is over: what is still waiting never came out
        void finish() override {
            if(waiting.empty()) return;
            reporter::instance().error(format("[%s] %zu expected results never came out", name.c_str(), waiting.size()));
        }

        const std::string &get_name() const override {return name;}
        size_t get_pending() const override {return waiting.size();}
        int64_t get_checked() const override {return checked;}
        /// In clock cycles, only meaningful once something has been checked
        int64_t get_min_latency() const {return min_latency;}
        int64_t get_max_latency() const {return max_latency;}

    private:
        // the bench constructor delegates to these, which take the comparison in each of its forms
        scoreboard(const std::string &board_name, compare_function compare_beats, sc_time period) :
            name(board_name), compare(compare_beats), clock_period(period) {}
        scoreboard(const std::string &board_name, compare_function_without_tag compare_beats, sc_time period) :
            scoreboard(board_name, [compare_beats](const beat_type &expected, const beat_type &actual, uint64_t) {
                return compare_beats(expected, actual);
            }, period) {}

        /// The comparison is a member function of an object
        template<typename T>
        scoreboard(const std::string &name, const T &object, std::string (T::*method)(const beat_type &, const beat_type &, uint64_t) const, sc_time clock_period) :
            scoreboard(name, [&object, method](const beat_type &expected, const beat_type &actual, uint64_t tag) {
                return (object.*method)(expected, actual, tag);
            }, clock_period) {}

        /// The comparison of a test that has nothing to say about the input
        template<typename T>
        scoreboard(const std::string &name, const T &object, std::string (T::*method)(const beat_type &, const beat_type &) const, sc_time clock_period) :
            scoreboard(name, [&object, method](const beat_type &expected, const beat_type &actual) {
                return (object.*method)(expected, actual);
            }, clock_period) {}

        struct waiting_beat {
            beat_type beat;
            uint64_t tag;
            sc_time time;
        };

        std::string name;
        compare_function compare;
        sc_time clock_period;
        std::deque<waiting_beat> waiting;
        int64_t checked = 0;
        int64_t min_latency = INT64_MAX;
        int64_t max_latency = INT64_MIN;
    };

}

#endif //SCTB_SCOREBOARD_HPP
