#!/usr/bin/env python3
#  Copyright 2026 University of Nottingham
#  Author: Filippo Savi <filssavi@gmail.com>
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.

"""Terminal interface of the fCore fuzzer. It reads the database of the runs, and calls the fuzzer for anything that needs
a simulation. Needs Textual: pip install textual"""

import argparse
import asyncio
import hashlib
import json
import os
import random
import sqlite3
import subprocess
from pathlib import Path

from textual.app import App, ComposeResult
from textual.containers import Horizontal, Vertical
from textual.screen import ModalScreen
from textual.widgets.option_list import Option
from textual.widgets import Button, Checkbox, DataTable, Footer, Header, Input, Label, OptionList, RichLog, Static, TabbedContent, TabPane

repository = Path(__file__).resolve().parents[6]

# all the columns, a database from before the hashes does not have them
RUNS = "SELECT * FROM runs ORDER BY id DESC"

FAILURES = """
    SELECT programs.id, programs.outcome, COALESCE(programs.channels, runs.channels), length(programs.image) / 4,
           COALESCE(divergences.opcode, ''), COALESCE(labels.cause, '')
    FROM programs JOIN runs ON runs.id = programs.run
         LEFT JOIN divergences ON divergences.program = programs.id LEFT JOIN labels ON labels.program = programs.id
    WHERE programs.run = ? AND programs.outcome != 'passed' ORDER BY 4, 1"""

# the failures that look the same, each with the shortest of its programs: with MIN, SQLite takes the other columns from the
# row that has the minimum
GROUPS = """
    SELECT programs.id, COUNT(*), programs.outcome, COALESCE(divergences.opcode, ''), COALESCE(labels.cause, ''),
           MIN(length(programs.image)) / 4
    FROM programs LEFT JOIN divergences ON divergences.program = programs.id
         LEFT JOIN labels ON labels.program = programs.id
    WHERE programs.run = ? AND programs.outcome != 'passed' GROUP BY 3, 4, 5 ORDER BY 2 DESC, 6"""

DETAILS = """
    SELECT divergences.*, labels.cause, labels.origin_opcode, labels.origin_distance
    FROM divergences LEFT JOIN labels ON labels.program = divergences.program WHERE divergences.program = ?"""

# the registers and flags the failures of a run diverge at first, whatever the channel, like the opcodes
REGISTERS = """
    SELECT CASE WHEN divergences.program IS NULL THEN 'unknown'
                ELSE (CASE WHEN divergences.flag THEN 'f' ELSE 'r' END) || divergences.register END AS name, COUNT(*),
           ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM programs WHERE run = ?1 AND outcome != 'passed'), 1)
    FROM programs LEFT JOIN divergences ON divergences.program = programs.id
    WHERE programs.run = ?1 AND programs.outcome != 'passed' GROUP BY name ORDER BY 2 DESC, divergences.flag, divergences.register"""

# the points of what a run has exercised, with the numbers of channels of each added up, like in the report of the fuzzer
POINT = "CASE WHEN instr(point, ', ') > 0 THEN substr(point, 1, instr(point, ', ') - 1) ELSE point END"
COVERAGE = f"""
    SELECT {POINT} AS name, SUM(hits > 0), COUNT(*), ROUND(100.0 * SUM(hits > 0) / COUNT(*), 1)
    FROM coverage WHERE run = ? GROUP BY name ORDER BY 4, MIN(rowid)"""
# the bins of a point that were never hit, and the channels of the ones that are counted by channel
MISSED = f"""
    SELECT bin, substr(point, length(?2) + 3) FROM coverage
    WHERE run = ?1 AND {POINT} = ?2 AND hits = 0 ORDER BY rowid"""

# the opcodes the failures of a run diverge at first, and the share of the failures each one has
OPCODES = """
    SELECT COALESCE(NULLIF(divergences.opcode, ''), 'unknown') AS name, COUNT(*),
           ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM programs WHERE run = ?1 AND outcome != 'passed'), 1)
    FROM programs LEFT JOIN divergences ON divergences.program = programs.id
    WHERE programs.run = ?1 AND programs.outcome != 'passed' GROUP BY name ORDER BY 2 DESC, 1"""

# the rows of a run, and of its programs, go from these tables, the ones of the programs first as they are found through them
PROGRAM_TABLES = ["inputs", "common_io", "differences", "divergences", "labels"]
RUN_TABLES = [("coverage", "run"), ("opcode_usage", "run"), ("programs", "run"), ("runs", "id")]

# the settings of a new run, and the option of the fuzzer each one is
SETTINGS = [("programs", "1000"), ("seed", "1"), ("channels", "1"), ("max-size", "150"),
            ("registers", "9")]


# the settings each preset fills in, the seed and the number of jobs are left as they are. The ones saved from the interface
# are added to these, or replace the one with the same name
PRESET_SETTINGS = ["programs", "channels", "max-size", "registers"]
PRESET_FILE = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "fcore_fuzz_tui" / "presets.json"
PRESETS = {
    "Smoke": {"programs": "100", "channels": "1", "max-size": "150"},
    "Channels": {"programs": "4000", "channels": "random", "max-size": "150"},
    "Short": {"programs": "4000", "channels": "1", "max-size": "12"},
}


def saved_presets():
    """The presets of the file, none when there is no file. Raises ValueError when it can not be read as presets"""
    if not PRESET_FILE.exists():
        return {}
    presets = json.loads(PRESET_FILE.read_text())
    if not isinstance(presets, dict) or not all(isinstance(values, dict) for values in presets.values()):
        raise ValueError("it does not hold presets")
    return presets


def save_preset(name, values):
    presets = saved_presets()
    presets[name] = values
    PRESET_FILE.parent.mkdir(parents=True, exist_ok=True)
    PRESET_FILE.write_text(json.dumps(presets, indent=4) + "\n")


class NewRun(ModalScreen):
    """Asks for the settings of a run, gives back the arguments of the fuzzer, or nothing when it is cancelled"""

    def compose(self) -> ComposeResult:
        with Vertical(classes="dialog"):
            yield Label("presets")
            yield OptionList(id="presets")
            for name, value in SETTINGS:
                yield Label(name)
                yield Input(value, id=name)
            yield Checkbox(f"single core, instead of a job on each of the {os.cpu_count()}", id="single-core")
            with Horizontal():
                yield Input(placeholder="preset name", id="preset-name")
                yield Button("Save preset", id="save")
            with Horizontal():
                yield Button("Start", id="start", variant="primary")
                yield Button("Random seed", id="randomize")
                yield Button("Cancel", id="cancel")

    def on_mount(self):
        self.list_presets()

    def list_presets(self):
        self.presets = dict(PRESETS)
        try:
            self.presets.update(saved_presets())
        except (OSError, ValueError) as failure:
            self.notify(f"{PRESET_FILE} is ignored: {failure}", severity="error")
        options = self.query_one("#presets", OptionList)
        options.clear_options()
        options.add_options([Option(name, id=name) for name in self.presets])

    def on_option_list_option_selected(self, event):
        for name, value in self.presets[event.option.id].items():
            if name in PRESET_SETTINGS:
                self.query_one(f"#{name}", Input).value = str(value)
        # saving again under this name changes the preset
        self.query_one("#preset-name", Input).value = event.option.id

    def save(self):
        name = self.query_one("#preset-name", Input).value.strip()
        if not name:
            self.notify("give the preset a name first", severity="warning")
            return
        try:
            save_preset(name, {setting: self.query_one(f"#{setting}", Input).value.strip() for setting in PRESET_SETTINGS})
        except (OSError, ValueError) as failure:
            # a file that can not be read is left as it is, and not written over
            self.notify(f"the preset was not saved: {failure}", severity="error")
            return
        self.list_presets()
        self.notify(f"saved preset {name}")

    def on_button_pressed(self, event):
        if event.button.id == "save":
            self.save()
            return
        if event.button.id == "randomize":
            # filled in and not picked by the fuzzer, to be seen before the run starts. The jobs add their number to it
            self.query_one("#seed", Input).value = str(random.randrange(1, 2**31 - 1000))
            return
        if event.button.id != "start":
            self.dismiss(None)
            return
        values = {name: self.query_one(f"#{name}", Input).value.strip() for name, _ in SETTINGS}
        arguments = [values.pop("programs")]
        arguments += [f"--{name}={value}" for name, value in values.items() if value]
        arguments.append(f"--jobs={1 if self.query_one('#single-core', Checkbox).value else os.cpu_count()}")
        self.dismiss(arguments)


class Confirm(ModalScreen):
    """Asks before something that can not be undone, gives back whether to go on"""

    def __init__(self, question, action="Delete"):
        super().__init__()
        self.question = question
        self.action = action

    def compose(self) -> ComposeResult:
        with Vertical(classes="dialog"):
            yield Label(self.question)
            with Horizontal():
                yield Button(self.action, id="yes", variant="error")
                yield Button("Cancel", id="no")

    def on_button_pressed(self, event):
        self.dismiss(event.button.id == "yes")


class FuzzTui(App):
    TITLE = "fCore fuzzer"
    CSS = """
        .dialog Horizontal { height: auto; }
        #presets { height: auto; max-height: 8; }
        #preset-name { width: 1fr; }
        .dialog { width: 60; height: auto; max-height: 100%; overflow-y: auto; margin: 2 4; padding: 1 2; border: round $accent; background: $surface; }
        NewRun, Confirm { align: center middle; }
        #runs { height: 10; border: round $accent; }
        #failures, #groups { height: 2fr; }
        #coverage, #missed { height: 1fr; }
        .details { height: 1fr; border: round $accent; padding: 0 1; }
    """
    BINDINGS = [
        ("r", "replay", "Replay"),
        ("d", "disassemble", "Disassemble"),
        ("w", "waveform", "Save waveform"),
        ("n", "new_run", "New run"),
        ("a", "rerun", "Run again"),
        ("b", "build", "Build"),
        ("B", "rebuild", "Rebuild"),
        ("x", "delete_run", "Delete run"),
        ("c", "clear", "Clear database"),
        ("f5", "reload", "Reload"),
        ("q", "quit", "Quit"),
    ]

    def __init__(self, fuzzer, database):
        super().__init__()
        # the version of the interface itself, the runs have the ones of what they were made with
        self.sub_title = "tui " + hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:12]
        self.fuzzer = fuzzer
        self.database = database
        self.run_id = None
        self.program_id = None
        # a replay or a disassembly that has not finished yet
        self.busy = False

    def compose(self) -> ComposeResult:
        yield Header()
        # the run highlighted here is the one the tabs below are about
        yield DataTable(id="runs", cursor_type="row")
        with TabbedContent():
            with TabPane("Failures", id="failures-tab"):
                yield DataTable(id="failures", cursor_type="row")
                yield Static(classes="details", markup=False)
            with TabPane("Groups", id="groups-tab"):
                yield DataTable(id="groups", cursor_type="row")
                yield Static(classes="details", markup=False)
            with TabPane("Opcodes", id="opcodes-tab"):
                yield DataTable(id="opcodes", cursor_type="row")
            with TabPane("Registers", id="registers-tab"):
                yield DataTable(id="registers", cursor_type="row")
            with TabPane("Coverage", id="coverage-tab"):
                yield DataTable(id="coverage", cursor_type="row")
                yield DataTable(id="missed", cursor_type="row")
            with TabPane("Output", id="output-tab"):
                yield RichLog(id="output")
        yield Footer()

    def on_mount(self):
        runs = self.query_one("#runs", DataTable)
        runs.border_title = "runs"
        runs.add_columns("run", "started", "seed", "programs", "channels", "failed", "rtl", "fuzzer")
        runs.focus()
        self.query_one("#failures", DataTable).add_columns("program", "outcome", "channels", "words", "opcode", "cause")
        self.query_one("#groups", DataTable).add_columns("shortest", "programs", "outcome", "opcode", "cause", "words")
        self.query_one("#opcodes", DataTable).add_columns("opcode", "failures", "% of failures")
        self.query_one("#registers", DataTable).add_columns("register", "failures", "% of failures")
        self.query_one("#coverage", DataTable).add_columns("point", "hit", "bins", "% hit")
        self.query_one("#missed", DataTable).add_columns("never hit", "channels")
        self.action_reload()

    def rows(self, sql, *arguments):
        """The rows of a query, none when there is no database yet, or it is from before the table was added"""
        if not self.database.exists():
            return []
        connection = sqlite3.connect(f"file:{self.database}?mode=ro", uri=True)
        connection.row_factory = sqlite3.Row
        try:
            return connection.execute(sql, arguments).fetchall()
        except sqlite3.OperationalError as failure:
            self.notify(str(failure), severity="error")
            return []
        finally:
            connection.close()

    def fill(self, table_id, rows):
        table = self.query_one(table_id, DataTable)
        table.clear()
        for row in rows:
            table.add_row(*row, key=str(row[0]))

    def action_reload(self):
        runs = self.rows(RUNS)
        self.run_id = runs[0]["id"] if runs else None
        self.fill("#runs", [(r["id"], r["started"], r["seed"], r["programs"], str(r["channels"] or "random"), r["failed"],
                            stored_hash(r, "rtl_hash"), stored_hash(r, "fuzzer_hash")) for r in runs])
        self.show_run()

    def show_run(self):
        self.program_id = None
        self.show_details("")
        self.fill("#failures", self.rows(FAILURES, self.run_id))
        self.fill("#groups", self.rows(GROUPS, self.run_id))
        self.fill("#opcodes", self.rows(OPCODES, self.run_id))
        self.fill("#registers", self.rows(REGISTERS, self.run_id))
        self.query_one("#missed", DataTable).clear()
        self.fill("#coverage", self.rows(COVERAGE, self.run_id))

    def show_program(self):
        found = self.rows(DETAILS, self.program_id)
        if not found:
            self.show_details("no divergence is stored for this program")
            return
        divergence = dict(found[0])
        kind = "f" if divergence.get("flag") else "r"
        lines = [
            f"instruction {divergence['instruction']}: {divergence['text']}",
            f"operands: {divergence['operands']}",
            f"{kind}{divergence['register']} of channel {divergence['channel']}: "
            f"core {hexadecimal(divergence['core'])}, emulator {hexadecimal(divergence['emulator'])}",
            f"cause: {divergence['cause']}",
        ]
        if divergence["origin_opcode"]:
            lines.append(f"the core has the result of a {divergence['origin_opcode']}, distance {divergence['origin_distance']}")
        self.show_details("\n".join(lines))

    def show_details(self, text):
        for details in self.query(".details"):
            details.update(text)

    def select_from(self, table):
        """Makes the program under the cursor of a table of failures the one the keys act on"""
        if table.row_count == 0:
            return
        self.program_id = int(table.coordinate_to_cell_key((table.cursor_row, 0)).row_key.value)
        self.show_program()

    def on_tabbed_content_tab_activated(self, event):
        # each table of failures has its own cursor, the program is the one of the table that is on screen
        for table in event.pane.query("#failures, #groups"):
            self.select_from(table)

    def on_data_table_row_highlighted(self, event):
        if event.row_key is None:
            return
        if event.data_table.id == "runs":
            self.run_id = int(event.row_key.value)
            self.show_run()
        elif event.data_table.id == "coverage":
            self.show_missed(event.row_key.value)
        elif f"{event.data_table.id}-tab" == self.query_one(TabbedContent).active:
            if event.data_table.id in ("failures", "groups"):
                self.select_from(event.data_table)

    def show_missed(self, point):
        table = self.query_one("#missed", DataTable)
        table.clear()
        # the same bin can be missed with more than one number of channels, the rows have no key of their own
        for row in self.rows(MISSED, self.run_id, point):
            table.add_row(*row)

    def on_data_table_header_selected(self, event):
        event.data_table.sort(event.column_key)
        # sorting moves the rows under the cursor
        if event.data_table.id in ("failures", "groups"):
            self.select_from(event.data_table)

    def command(self, *arguments):
        return [str(self.fuzzer), *arguments, f"--db={self.database}"]

    def fuzzer_is_there(self):
        if os.access(self.fuzzer, os.X_OK):
            return True
        self.notify(f"there is no fuzzer at {self.fuzzer}, build the fcore_fuzz target first", severity="error")
        return False

    def show_output(self, *arguments):
        """Runs the fuzzer on the selected program and shows what it prints"""
        if self.program_id is None:
            self.notify("select a program in the failures or the groups first", severity="warning")
            return
        if self.busy:
            self.notify("the fuzzer is still running", severity="warning")
            return
        if not self.fuzzer_is_there():
            return
        self.busy = True
        log = self.query_one("#output", RichLog)
        log.clear()
        log.loading = True
        self.query_one(TabbedContent).active = "output-tab"
        self.run_worker(self.run_fuzzer(arguments))

    async def run_fuzzer(self, arguments):
        # the exit code is not zero for a program that diverges too, so what it prints is shown whatever it is
        process = await asyncio.create_subprocess_exec(*self.command(*arguments), stdout=asyncio.subprocess.PIPE,
                                                       stderr=asyncio.subprocess.STDOUT)
        output, _ = await process.communicate()
        log = self.query_one("#output", RichLog)
        log.loading = False
        log.write(output.decode(errors="replace"))
        self.busy = False

    def action_replay(self):
        self.show_output(f"--replay={self.program_id}")

    def action_disassemble(self):
        self.show_output(f"--disassemble={self.program_id}")

    def action_waveform(self):
        self.show_output(f"--replay={self.program_id}", "--save-fst")

    def action_new_run(self):
        self.push_screen(NewRun(), self.start_run)

    def start_run(self, arguments):
        if arguments is None or not self.fuzzer_is_there():
            return
        # the interface makes way for the fuzzer, which shows its own progress and report
        with self.suspend():
            try:
                subprocess.run(self.command(*arguments))
                input("press enter to go back")
            except KeyboardInterrupt:
                pass
        self.action_reload()

    def action_rerun(self):
        runs = self.rows("SELECT * FROM runs WHERE id = ?", self.run_id)
        if not runs:
            self.notify("there is no run to run again", severity="warning")
            return
        run = runs[0]
        # the programs depend on the number of registers and of jobs too, which older runs did not store
        stored = "registers" in run.keys() and run["registers"] is not None
        registers = run["registers"] if stored else dict(SETTINGS)["registers"]
        jobs = run["jobs"] if stored else os.cpu_count()
        arguments = [str(run["programs"]), f"--seed={run['seed']}", f"--channels={run['channels'] or 'random'}",
                     f"--min-size={run['min_size']}", f"--max-size={run['max_size']}",
                     f"--registers={registers}", f"--jobs={jobs}"]
        question = f"Run {self.run_id} again?\n{' '.join(arguments)}"
        if not stored:
            question += "\nIt did not store its registers and jobs, the programs may not be the same"
        self.push_screen(Confirm(question, "Run"), lambda confirmed: self.start_run(arguments if confirmed else None))

    def action_delete_run(self):
        if self.run_id is None:
            self.notify("there is no run to delete", severity="warning")
            return
        self.push_screen(Confirm(f"Delete run {self.run_id} and its programs?"), self.delete_run)

    def delete_run(self, confirmed):
        if not confirmed:
            return
        connection = sqlite3.connect(self.database, timeout=60)
        try:
            # all of the run or nothing of it
            with connection:
                # a database from before a table was added does not have it
                tables = {row[0] for row in connection.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
                for table in PROGRAM_TABLES:
                    if table in tables:
                        connection.execute(f"DELETE FROM {table} WHERE program IN (SELECT id FROM programs WHERE run = ?)",
                                           (self.run_id,))
                for table, column in RUN_TABLES:
                    if table in tables:
                        connection.execute(f"DELETE FROM {table} WHERE {column} = ?", (self.run_id,))
        except sqlite3.Error as failure:
            self.notify(f"the run was not deleted: {failure}", severity="error")
        finally:
            connection.close()
        self.action_reload()

    def action_build(self):
        self.build()

    def action_rebuild(self):
        # everything in the build folder is made again, which takes a while
        self.build("--clean-first")

    def build(self, *options):
        """Builds the fuzzer in the folder it is in, which has to be configured already"""
        folder = self.fuzzer.parent
        if not (folder / "CMakeCache.txt").is_file():
            self.notify(f"{folder} is not a configured build folder, run cmake on it first", severity="error")
            return
        if self.busy:
            self.notify("the fuzzer is still running", severity="warning")
            return
        with self.suspend():
            try:
                command = ["cmake", "--build", str(folder), "--target", "fcore_fuzz", f"-j{os.cpu_count()}", *options]
                result = subprocess.run(command)
                print("build done" if result.returncode == 0 else "the build FAILED")
                input("press enter to go back")
            except KeyboardInterrupt:
                pass

    def action_clear(self):
        self.push_screen(Confirm(f"Delete every run stored in {self.database.name}?"), self.clear_database)

    def clear_database(self, confirmed):
        if not confirmed or not self.fuzzer_is_there():
            return
        result = subprocess.run(self.command("--clear"), capture_output=True, text=True)
        if self.database.exists():
            self.notify(f"the database was not deleted: {(result.stdout + result.stderr).strip()[-300:]}", severity="error")
        self.action_reload()


def stored_hash(run, column):
    return (run[column] or "") if column in run.keys() else ""


def hexadecimal(value):
    return "nothing" if value is None else f"{value:08x}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fuzzer", type=Path, default=repository / "build_fuzz" / "fcore_fuzz")
    parser.add_argument("--db", type=Path, default=Path("fuzz.sqlite"))
    arguments = parser.parse_args()
    FuzzTui(arguments.fuzzer.resolve(), arguments.db.resolve()).run()


if __name__ == "__main__":
    main()
