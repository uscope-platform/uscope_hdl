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

#ifndef SCTB_ARRAY_HPP
#define SCTB_ARRAY_HPP

#include <cstddef>
#include <deque>
#include <string>
#include <utility>

#include "sctb/bench.hpp"

namespace sctb {

    /// A number of endpoints of the same kind, called <prefix>0, <prefix>1 and so on, each made with the bench and
    /// the same other arguments, for the ports of a device that come in numbered groups:
    ///
    ///     sctb::array<sctb::axil_responder> slaves{*this, "axil_out", 8};
    ///
    /// They are kept in a deque, which never moves what it holds, as the objects of SystemC can not be moved
    template<typename T>
    class array {
    public:
        template<typename... Args>
        array(bench &tb, const std::string &prefix, size_t count, const Args &... args) {
            for(size_t i = 0; i < count; i++) items.emplace_back(tb, prefix + std::to_string(i), args...);
        }
        /// Empty, for elements whose arguments differ from one to the other, which emplace() adds one by one
        array() = default;
        array(const array &) = delete;
        array &operator=(const array &) = delete;

        /// Makes one more element at the end with these arguments, for example in the constructor of the test:
        ///     for(size_t i = 0; i < slaves.size(); i++) slave_boards.emplace(*this, "slave" + std::to_string(i), model, ..., slaves[i]);
        template<typename... Args>
        T &emplace(Args &&... args) {
            items.emplace_back(std::forward<Args>(args)...);
            return items.back();
        }

        T &operator[](size_t index) {return items[index];}
        const T &operator[](size_t index) const {return items[index];}
        size_t size() const {return items.size();}
        auto begin() {return items.begin();}
        auto end() {return items.end();}
        auto begin() const {return items.begin();}
        auto end() const {return items.end();}

    private:
        std::deque<T> items;
    };

}

#endif //SCTB_ARRAY_HPP
