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

#include "fuzz_store.hpp"

#include <sqlite3.h>

#include <cstring>
#include <stdexcept>

namespace {

    // the registers of a channel in the register file
    constexpr uint32_t registers = 64;

    // a prepared statement, finalized when it goes out of scope
    class statement {
    public:
        statement(sqlite3 *database, const char *sql) : database(database) {
            if(sqlite3_prepare_v2(database, sql, -1, &handle, nullptr) != SQLITE_OK) {
                throw std::runtime_error(std::string("fuzz database: ") + sqlite3_errmsg(database));
            }
        }
        ~statement() {sqlite3_finalize(handle);}
        statement(const statement &) = delete;
        statement &operator=(const statement &) = delete;

        statement &bind(int index, int64_t value) {check(sqlite3_bind_int64(handle, index, value)); return *this;}
        statement &bind(int index, const std::string &value) {
            check(sqlite3_bind_text(handle, index, value.c_str(), static_cast<int>(value.size()), SQLITE_TRANSIENT));
            return *this;
        }
        statement &bind(int index, const std::optional<uint32_t> &value) {
            check(value.has_value() ? sqlite3_bind_int64(handle, index, *value) : sqlite3_bind_null(handle, index));
            return *this;
        }
        statement &bind(int index, const std::vector<uint32_t> &words) {
            check(sqlite3_bind_blob(handle, index, words.data(), static_cast<int>(words.size() * sizeof(uint32_t)), SQLITE_TRANSIENT));
            return *this;
        }

        /// true while there is a row to read
        bool step() {
            const int code = sqlite3_step(handle);
            if(code == SQLITE_ROW) return true;
            if(code == SQLITE_DONE) return false;
            throw std::runtime_error(std::string("fuzz database: ") + sqlite3_errmsg(database));
        }

        int64_t integer(int column) const {return sqlite3_column_int64(handle, column);}
        std::string text(int column) const {
            const auto value = reinterpret_cast<const char *>(sqlite3_column_text(handle, column));
            return value == nullptr ? std::string() : std::string(value);
        }
        std::vector<uint32_t> words(int column) const {
            std::vector<uint32_t> result(static_cast<size_t>(sqlite3_column_bytes(handle, column)) / sizeof(uint32_t));
            if(!result.empty()) std::memcpy(result.data(), sqlite3_column_blob(handle, column), result.size() * sizeof(uint32_t));
            return result;
        }

    private:
        void check(int code) {
            if(code != SQLITE_OK) throw std::runtime_error(std::string("fuzz database: ") + sqlite3_errmsg(database));
        }

        sqlite3 *database;
        sqlite3_stmt *handle = nullptr;
    };

}

fuzz_store::fuzz_store(const std::string &path) {
    if(sqlite3_open(path.c_str(), &database) != SQLITE_OK) fail("can not open " + path);
    // the jobs of a run write at the same time, one waits for the other instead of failing
    sqlite3_busy_timeout(database, 60000);
    execute(R"(
        CREATE TABLE IF NOT EXISTS runs(
            id INTEGER PRIMARY KEY,
            started TEXT DEFAULT (datetime('now')),
            seed INTEGER,
            programs INTEGER,
            min_size INTEGER,
            max_size INTEGER,
            failed INTEGER,
            hdl_version TEXT,
            toolchain_version TEXT,
            channels INTEGER NOT NULL DEFAULT 1
        );
        CREATE TABLE IF NOT EXISTS programs(
            id INTEGER PRIMARY KEY,
            run INTEGER REFERENCES runs(id),
            number INTEGER,
            outcome TEXT,
            cycles INTEGER,
            image BLOB,
            expected BLOB,
            reference TEXT,
            channels INTEGER
        );
        CREATE TABLE IF NOT EXISTS inputs(
            program INTEGER REFERENCES programs(id),
            register INTEGER,
            value INTEGER,
            channel INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS common_io(
            program INTEGER REFERENCES programs(id),
            cell INTEGER,
            value INTEGER
        );
        CREATE TABLE IF NOT EXISTS differences(
            program INTEGER REFERENCES programs(id),
            register INTEGER,
            core INTEGER,
            emulator INTEGER,
            channel INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS divergences(
            program INTEGER REFERENCES programs(id),
            instruction INTEGER,
            opcode TEXT,
            text TEXT,
            register INTEGER,
            core INTEGER,
            emulator INTEGER,
            operands TEXT,
            channel INTEGER NOT NULL DEFAULT 0,
            flag INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS labels(
            program INTEGER REFERENCES programs(id),
            cause TEXT,
            origin_opcode TEXT,
            origin_distance INTEGER
        );
        CREATE TABLE IF NOT EXISTS coverage(
            run INTEGER REFERENCES runs(id),
            point TEXT,
            bin TEXT,
            hits INTEGER,
            UNIQUE(run, point, bin)
        );
        CREATE TABLE IF NOT EXISTS opcode_usage(
            run INTEGER REFERENCES runs(id),
            opcode TEXT,
            passed INTEGER,
            failed INTEGER,
            UNIQUE(run, opcode)
        );
    )");
    // the tables of an older database are left as they were by the statements above
    execute("BEGIN IMMEDIATE");
    add_column("runs", "channels", "INTEGER NOT NULL DEFAULT 1");
    add_column("runs", "rtl_hash", "TEXT");
    add_column("runs", "fuzzer_hash", "TEXT");
    add_column("runs", "registers", "INTEGER");
    add_column("runs", "jobs", "INTEGER");
    add_column("programs", "channels", "INTEGER");
    add_column("inputs", "channel", "INTEGER NOT NULL DEFAULT 0");
    add_column("differences", "channel", "INTEGER NOT NULL DEFAULT 0");
    add_column("divergences", "channel", "INTEGER NOT NULL DEFAULT 0");
    add_column("divergences", "flag", "INTEGER NOT NULL DEFAULT 0");
    execute("COMMIT");
}

void fuzz_store::add_column(const std::string &table, const std::string &column, const std::string &type) {
    {
        statement select(database, "SELECT 1 FROM pragma_table_info(?) WHERE name = ?");
        select.bind(1, table).bind(2, column);
        if(select.step()) return;
    }
    execute("ALTER TABLE " + table + " ADD COLUMN " + column + " " + type);
}

fuzz_store::~fuzz_store() {
    sqlite3_close(database);
}

void fuzz_store::execute(const std::string &sql) {
    char *message = nullptr;
    if(sqlite3_exec(database, sql.c_str(), nullptr, nullptr, &message) != SQLITE_OK) {
        const std::string what = message == nullptr ? "unknown error" : message;
        sqlite3_free(message);
        fail(what);
    }
}

void fuzz_store::fail(const std::string &what) {
    throw std::runtime_error("fuzz database: " + what);
}

int64_t fuzz_store::begin_run(const fuzz_run_info &info) {
    statement insert(database, "INSERT INTO runs(seed, programs, min_size, max_size, failed, hdl_version, toolchain_version, channels, rtl_hash, "
                               "fuzzer_hash, registers, jobs) VALUES(?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?)");
    insert.bind(1, info.seed).bind(2, info.programs).bind(3, info.min_size).bind(4, info.max_size)
          .bind(5, info.hdl_version).bind(6, info.toolchain_version).bind(7, info.channels)
          .bind(8, info.rtl_hash).bind(9, info.fuzzer_hash)
          .bind(10, info.registers).bind(11, info.jobs);
    insert.step();
    return sqlite3_last_insert_rowid(database);
}

void fuzz_store::finish_run(int64_t run, int64_t failed) {
    statement update(database, "UPDATE runs SET failed = failed + ? WHERE id = ?");
    update.bind(1, failed).bind(2, run);
    update.step();
}

int64_t fuzz_store::store_program(int64_t run, int64_t number, const std::string &outcome, int64_t cycles, const fuzz_case &program,
                                  const std::vector<register_difference> &differences,
                                  const std::optional<program_divergence> &divergence) {
    // a program and its rows go in together
    execute("BEGIN IMMEDIATE");
    std::vector<uint32_t> expected;
    for(const std::vector<uint32_t> &channel : program.expected) expected.insert(expected.end(), channel.begin(), channel.end());
    statement insert(database, "INSERT INTO programs(run, number, outcome, cycles, image, expected, reference, channels) "
                               "VALUES(?, ?, ?, ?, ?, ?, ?, ?)");
    insert.bind(1, run).bind(2, number).bind(3, outcome).bind(4, cycles).bind(5, program.image).bind(6, expected)
          .bind(7, program.reference).bind(8, static_cast<int64_t>(program.inputs.size()));
    insert.step();
    const int64_t id = sqlite3_last_insert_rowid(database);

    for(const auto &[cell, value] : program.common_io){
        statement common(database, "INSERT INTO common_io(program, cell, value) VALUES(?, ?, ?)");
        common.bind(1, id).bind(2, cell).bind(3, value);
        common.step();
    }
    for(size_t channel = 0; channel < program.inputs.size(); channel++){
        for(const auto &[reg, value] : program.inputs[channel]){
            statement input(database, "INSERT INTO inputs(program, register, value, channel) VALUES(?, ?, ?, ?)");
            input.bind(1, id).bind(2, reg).bind(3, value).bind(4, static_cast<int64_t>(channel));
            input.step();
        }
    }
    for(const register_difference &difference : differences){
        statement row(database, "INSERT INTO differences(program, register, core, emulator, channel) VALUES(?, ?, ?, ?, ?)");
        row.bind(1, id).bind(2, difference.reg % registers).bind(3, difference.core).bind(4, difference.emulator)
           .bind(5, difference.reg / registers);
        row.step();
    }
    if(divergence.has_value()) {
        statement row(database, "INSERT INTO divergences(program, instruction, opcode, text, register, core, emulator, operands, channel, flag) "
                                "VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
        row.bind(1, id).bind(3, divergence->opcode).bind(4, divergence->text).bind(5, divergence->reg % registers).bind(6, divergence->core)
           .bind(7, divergence->emulator).bind(8, divergence->operands).bind(9, divergence->reg / registers)
           .bind(10, static_cast<uint32_t>(divergence->flag));
        if(divergence->instruction >= 0) row.bind(2, divergence->instruction);
        row.step();

        // what is not bound is NULL
        statement label(database, "INSERT INTO labels(program, cause, origin_opcode, origin_distance) VALUES(?, ?, ?, ?)");
        label.bind(1, id).bind(2, divergence->cause);
        if(!divergence->origin_opcode.empty()) label.bind(3, divergence->origin_opcode);
        if(divergence->origin_distance.has_value()) label.bind(4, *divergence->origin_distance);
        label.step();
    }
    execute("COMMIT");
    return id;
}

void fuzz_store::add_coverage(int64_t run, const std::vector<coverage_bin> &bins) {
    execute("BEGIN IMMEDIATE");
    for(const coverage_bin &bin : bins){
        statement row(database, "INSERT INTO coverage(run, point, bin, hits) VALUES(?, ?, ?, ?) "
                                "ON CONFLICT(run, point, bin) DO UPDATE SET hits = hits + excluded.hits");
        row.bind(1, run).bind(2, bin.point).bind(3, bin.name).bind(4, bin.hits);
        row.step();
    }
    execute("COMMIT");
}

void fuzz_store::add_opcode_usage(int64_t run, const std::map<std::string, opcode_usage_line> &usage) {
    execute("BEGIN IMMEDIATE");
    for(const auto &[opcode, counts] : usage){
        statement row(database, "INSERT INTO opcode_usage(run, opcode, passed, failed) VALUES(?, ?, ?, ?) "
                                "ON CONFLICT(run, opcode) DO UPDATE SET passed = passed + excluded.passed, failed = failed + excluded.failed");
        row.bind(1, run).bind(2, opcode).bind(3, counts.passed).bind(4, counts.failed);
        row.step();
    }
    execute("COMMIT");
}

std::vector<opcode_usage_line> fuzz_store::opcode_usage() {
    statement select(database, "SELECT opcode, passed, failed FROM opcode_usage WHERE run = (SELECT MAX(id) FROM runs) "
                               "ORDER BY CAST(failed AS REAL) / (passed + failed) DESC, opcode");
    std::vector<opcode_usage_line> result;
    while(select.step()) result.push_back({select.text(0), select.integer(1), select.integer(2)});
    return result;
}

run_report fuzz_store::summarise(int64_t run) {
    // every query gives a name, how many programs have it, and the shortest of them: with MIN, SQLite takes the other
    // columns from the row that has the minimum
    const auto lines = [&](const std::string &name, const std::string &table, const std::string &filter) {
        const std::string sql = "SELECT " + name + " AS name, COUNT(*), programs.id, MIN(length(programs.image)) FROM programs " + table +
                                " WHERE programs.run = ? AND programs.outcome != 'passed' " + filter +
                                " GROUP BY name ORDER BY COUNT(*) DESC LIMIT 30";
        statement select(database, sql.c_str());
        select.bind(1, run);
        std::vector<report_line> result;
        while(select.step()) result.push_back({select.text(0), select.integer(1), select.integer(2)});
        return result;
    };
    const std::string divergences = "JOIN divergences ON divergences.program = programs.id";
    const std::string labels = "JOIN labels ON labels.program = programs.id";

    run_report result;
    result.outcomes = lines("programs.outcome", "", "");
    result.channels = lines("COALESCE(programs.channels, 1) || ' channels'", "", "");
    result.opcodes = lines("COALESCE(NULLIF(divergences.opcode, ''), 'unknown')", divergences, "");
    result.causes = lines("labels.cause", labels, "");
    result.origins = lines("COALESCE(NULLIF(divergences.opcode, ''), 'unknown') || ' got ' || labels.origin_opcode",
                           divergences + " " + labels, "AND labels.origin_opcode IS NOT NULL");
    result.distances = lines("CASE WHEN labels.origin_distance > 0 THEN labels.origin_distance || ' before' "
                             "ELSE -labels.origin_distance || ' after' END",
                             labels, "AND labels.origin_distance IS NOT NULL");
    if(result.origins.size() > 10) result.origins.resize(10);
    if(result.distances.size() > 10) result.distances.resize(10);

    // in the order the points were first stored in. The numbers of channels of a point, which follow it after a comma,
    // are added up, or the report of a run with all of them would be too long to read
    statement points(database, "SELECT CASE WHEN instr(point, ', ') > 0 THEN substr(point, 1, instr(point, ', ') - 1) ELSE point END AS name, "
                               "SUM(hits > 0), COUNT(*) FROM coverage WHERE run = ? GROUP BY name ORDER BY MIN(rowid)");
    points.bind(1, run);
    while(points.step()) result.coverage.push_back({points.text(0), points.integer(1), points.integer(2), {}});
    for(coverage_line &line : result.coverage){
        statement missed(database, "SELECT CASE WHEN point = ?2 THEN bin ELSE bin || ' (' || substr(point, length(?2) + 3) || ')' END "
                                   "FROM coverage WHERE run = ?1 AND (point = ?2 OR substr(point, 1, length(?2) + 2) = ?2 || ', ') "
                                   "AND hits = 0 ORDER BY rowid LIMIT 3");
        missed.bind(1, run).bind(2, line.point);
        while(missed.step()) line.missed.push_back(missed.text(0));
    }
    return result;
}

stored_program fuzz_store::load_program(int64_t id) {
    statement select(database, "SELECT programs.run, programs.number, runs.seed, programs.outcome, programs.image, programs.expected, "
                               "programs.reference, COALESCE(programs.channels, runs.channels) FROM programs JOIN runs ON runs.id = programs.run "
                               "WHERE programs.id = ?");
    select.bind(1, id);
    if(!select.step()) fail("there is no program " + std::to_string(id));
    stored_program result;
    result.id = id;
    result.run = select.integer(0);
    result.number = select.integer(1);
    result.seed = static_cast<uint32_t>(select.integer(2));
    result.outcome = select.text(3);
    result.program.image = select.words(4);
    result.program.reference = select.text(6);
    const size_t channels = static_cast<size_t>(select.integer(7));
    const std::vector<uint32_t> expected = select.words(5);
    const size_t per_channel = expected.size() / channels;
    for(size_t channel = 0; channel < channels; channel++){
        const auto start = expected.begin() + static_cast<std::ptrdiff_t>(channel * per_channel);
        result.program.expected.emplace_back(start, start + static_cast<std::ptrdiff_t>(per_channel));
    }
    result.program.inputs.resize(channels);

    statement inputs(database, "SELECT register, value, channel FROM inputs WHERE program = ?");
    inputs.bind(1, id);
    while(inputs.step()) {
        result.program.inputs.at(static_cast<size_t>(inputs.integer(2)))[static_cast<uint32_t>(inputs.integer(0))] =
            static_cast<uint32_t>(inputs.integer(1));
    }
    statement common(database, "SELECT cell, value FROM common_io WHERE program = ?");
    common.bind(1, id);
    while(common.step()) result.program.common_io[static_cast<uint32_t>(common.integer(0))] = static_cast<uint32_t>(common.integer(1));
    return result;
}
