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

#ifndef SCTB_CHECKER_HPP
#define SCTB_CHECKER_HPP

#include <cstddef>
#include <cstdint>
#include <string>

namespace sctb {

    /// What the bench needs of a check to end a test: whether it still waits for something, and how to close it.
    /// A scoreboard or another check made with the bench registers itself, so bench::end_test() drains and finishes it
    /// without the test listing it. A registered check must not be moved, the bench keeps its address
    class checker {
    public:
        virtual ~checker() = default;

        virtual const std::string &get_name() const = 0;
        /// What was expected and has not come yet
        virtual size_t get_pending() const = 0;
        virtual int64_t get_checked() const = 0;
        /// To be called when the test is over: what is still pending never came
        virtual void finish() = 0;
    };

}

#endif //SCTB_CHECKER_HPP
