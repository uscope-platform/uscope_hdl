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

#ifndef SCTB_UNORDERED_BOARD_HPP
#define SCTB_UNORDERED_BOARD_HPP

#include <systemc.h>

#include <cstdint>
#include <functional>
#include <list>
#include <string>
#include <utility>

#include "sctb/bench.hpp"
#include "sctb/checker.hpp"
#include "sctb/report.hpp"

namespace sctb {

    /// Checks that what comes out is what was expected, in any order: every expected beat has to come exactly once.
    /// For a place where the order depends on a choice of the device, like the order an arbiter lets masters through.
    /// The comparison says whether two beats are the same one, empty when they are
    template<typename beat_type>
    class unordered_board : public checker {
    public:
        using compare_function = std::function<std::string(const beat_type &expected, const beat_type &actual)>;

        unordered_board(bench &tb, const std::string &board_name, compare_function compare_beats) :
            name(board_name), compare(std::move(compare_beats)) {
            tb.add_checker(*this);
        }
        /// The comparison is a member function of an object
        template<typename T>
        unordered_board(bench &tb, const std::string &board_name, const T &object, std::string (T::*method)(const beat_type &, const beat_type &) const) :
            unordered_board(tb, board_name, [&object, method](const beat_type &expected, const beat_type &actual) {
                return (object.*method)(expected, actual);
            }) {}
        unordered_board(const unordered_board &) = delete;
        unordered_board &operator=(const unordered_board &) = delete;

        void expect(const beat_type &beat) {waiting.push_back(beat);}

        void observe(const beat_type &beat) {
            for(auto expected = waiting.begin(); expected != waiting.end(); ++expected){
                if(compare(*expected, beat).empty()) {
                    waiting.erase(expected);
                    checked++;
                    return;
                }
            }
            reporter::instance().error(format("[%s] at %s: a result that was not expected, or that came twice", name.c_str(),
                                              sc_time_stamp().to_string().c_str()));
        }

        void finish() override {
            if(waiting.empty()) return;
            reporter::instance().error(format("[%s] %zu expected results never came out", name.c_str(), waiting.size()));
        }

        const std::string &get_name() const override {return name;}
        size_t get_pending() const override {return waiting.size();}
        int64_t get_checked() const override {return checked;}

    private:
        std::string name;
        compare_function compare;
        std::list<beat_type> waiting;
        int64_t checked = 0;
    };

}

#endif //SCTB_UNORDERED_BOARD_HPP
