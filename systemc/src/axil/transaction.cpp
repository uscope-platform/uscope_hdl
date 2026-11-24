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

#include "sctb/axil/transaction.hpp"

#include "sctb/report.hpp"

namespace sctb {

    namespace {

        std::string address_text(uint64_t address) {return format("0x%llx", static_cast<unsigned long long>(address));}

    }

    std::string compare(const axil_write &expected, const axil_write &actual) {
        const std::string which = "write at " + address_text(expected.address);
        if(expected.address != actual.address) {
            return format("write: address is %s, expected %s", address_text(actual.address).c_str(), address_text(expected.address).c_str());
        }
        if(expected.data != actual.data) {
            return format("%s: data is 0x%llx, expected 0x%llx", which.c_str(), static_cast<unsigned long long>(actual.data),
                          static_cast<unsigned long long>(expected.data));
        }
        if(expected.strobe != actual.strobe) return format("%s: strobe is 0x%x, expected 0x%x", which.c_str(), actual.strobe, expected.strobe);
        if(expected.response != actual.response) {
            return format("%s: response is %s, expected %s", which.c_str(), to_string(actual.response), to_string(expected.response));
        }
        return {};
    }

    std::string compare(const axil_read &expected, const axil_read &actual) {
        const std::string which = "read at " + address_text(expected.address);
        if(expected.address != actual.address) {
            return format("read: address is %s, expected %s", address_text(actual.address).c_str(), address_text(expected.address).c_str());
        }
        if(expected.data != actual.data) {
            return format("%s: data is 0x%llx, expected 0x%llx", which.c_str(), static_cast<unsigned long long>(actual.data),
                          static_cast<unsigned long long>(expected.data));
        }
        if(expected.response != actual.response) {
            return format("%s: response is %s, expected %s", which.c_str(), to_string(actual.response), to_string(expected.response));
        }
        return {};
    }

}
