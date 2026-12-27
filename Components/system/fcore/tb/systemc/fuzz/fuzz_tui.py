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
import os
import sqlite3
import subprocess
from pathlib import Path

from textual.app import App, ComposeResult
from textual.containers import Horizontal, Vertical
from textual.screen import ModalScreen
from textual.widgets import Button, DataTable, Footer, Header, Input, Label, RichLog, Static, TabbedContent, TabPane

repository = Path(__file__).resolve().parents[6]

RUNS = "SELECT id, started, seed, programs, channels, failed FROM runs ORDER BY id DESC"

FAILURES = """
    SELECT programs.id, programs.outcome, COALESCE(programs.channels, runs.channels), length(programs.image) / 4,
           COALESCE(divergences.opcode, ''), COALESCE(labels.cause, '')
    FROM programs JOIN runs ON runs.id = programs.run
         LEFT JOIN divergences ON divergences.program = programs.id LEFT JOIN labels ON labels.program = programs.id
    WHERE programs.run = ? AND programs.outcome != 'passed' ORDER BY 4, 1"""

DETAILS = """
    SELECT divergences.*, labels.cause, labels.origin_opcode, labels.origin_distance
    FROM divergences LEFT JOIN labels ON labels.program = divergences.program WHERE divergences.program = ?"""

OPCODES = """
    SELECT opcode, passed, failed, ROUND(100.0 * failed / (passed + failed), 1) FROM opcode_usage
    WHERE run = ? ORDER BY 4 DESC, 1"""

# the settings of a new run, and the option of the fuzzer each one is
SETTINGS = [("programs", "1000"), ("jobs", "8"), ("seed", "1"), ("channels", "1"), ("max-size", "150")]


class NewRun(ModalScreen):
    """Asks for the settings of a run, gives back the arguments of the fuzzer, or nothing when it is cancelled"""

    def compose(self) -> ComposeResult:
        with Vertical(classes="dialog"):
            for name, value in SETTINGS:
                yield Label(name)
                yield Input(value, id=name)
            with Horizontal():
                yield Button("Start", id="start", variant="primary")
                yield Button("Cancel", id="cancel")

    def on_button_pressed(self, event):
        if event.button.id != "start":
            self.dismiss(None)
            return
        values = {name: self.query_one(f"#{name}", Input).value.strip() for name, _ in SETTINGS}
        arguments = [values.pop("programs")]
        arguments += [f"--{name}={value}" for name, value in values.items() if value]
        self.dismiss(arguments)


class Confirm(ModalScreen):
    """Asks before something that can not be undone, gives back whether to go on"""

    def __init__(self, question):
        super().__init__()
        self.question = question

    def compose(self) -> ComposeResult:
        with Vertical(classes="dialog"):
            yield Label(self.question)
            with Horizontal():
                yield Button("Delete", id="yes", variant="error")
                yield Button("Cancel", id="no")

    def on_button_pressed(self, event):
        self.dismiss(event.button.id == "yes")


class FuzzTui(App):
    TITLE = "fCore fuzzer"
    CSS = """
        .dialog { width: 60; height: auto; margin: 2 4; padding: 1 2; border: round $accent; background: $surface; }
        NewRun, Confirm { align: center middle; }
        #failures { height: 2fr; }
        #details { height: 1fr; border: round $accent; padding: 0 1; }
    """
    BINDINGS = [
        ("r", "replay", "Replay"),
        ("d", "disassemble", "Disassemble"),
        ("w", "waveform", "Save waveform"),
        ("n", "new_run", "New run"),
        ("c", "clear", "Clear database"),
        ("f5", "reload", "Reload"),
        ("q", "quit", "Quit"),
    ]

    def __init__(self, fuzzer, database):
        super().__init__()
        self.fuzzer = fuzzer
        self.database = database
        self.run_id = None
        self.program_id = None
        # a replay or a disassembly that has not finished yet
        self.busy = False

    def compose(self) -> ComposeResult:
        yield Header()
        with TabbedContent():
            with TabPane("Runs", id="runs-tab"):
                yield DataTable(id="runs", cursor_type="row")
            with TabPane("Failures", id="failures-tab"):
                yield DataTable(id="failures", cursor_type="row")
                yield Static(id="details", markup=False)
            with TabPane("Opcodes", id="opcodes-tab"):
                yield DataTable(id="opcodes", cursor_type="row")
            with TabPane("Output", id="output-tab"):
                yield RichLog(id="output")
        yield Footer()

    def on_mount(self):
        self.query_one("#runs", DataTable).add_columns("run", "started", "seed", "programs", "channels", "failed")
        self.query_one("#failures", DataTable).add_columns("program", "outcome", "channels", "words", "opcode", "cause")
        self.query_one("#opcodes", DataTable).add_columns("opcode", "passed", "failed", "failing %")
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
        self.fill("#runs", [(r["id"], r["started"], r["seed"], r["programs"], str(r["channels"] or "random"), r["failed"]) for r in runs])
        self.show_run()

    def show_run(self):
        self.program_id = None
        self.query_one("#details", Static).update("")
        self.fill("#failures", self.rows(FAILURES, self.run_id))
        self.fill("#opcodes", self.rows(OPCODES, self.run_id))

    def show_program(self):
        found = self.rows(DETAILS, self.program_id)
        if not found:
            self.query_one("#details", Static).update("no divergence is stored for this program")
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
        self.query_one("#details", Static).update("\n".join(lines))

    def on_data_table_row_highlighted(self, event):
        if event.row_key is None:
            return
        if event.data_table.id == "runs":
            self.run_id = int(event.row_key.value)
            self.show_run()
        elif event.data_table.id == "failures":
            self.program_id = int(event.row_key.value)
            self.show_program()

    def on_data_table_header_selected(self, event):
        event.data_table.sort(event.column_key)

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
            self.notify("select a program in the failures first", severity="warning")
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

    def action_clear(self):
        self.push_screen(Confirm(f"Delete every run stored in {self.database.name}?"), self.clear_database)

    def clear_database(self, confirmed):
        if not confirmed or not self.fuzzer_is_there():
            return
        result = subprocess.run(self.command("--clear"), capture_output=True, text=True)
        if self.database.exists():
            self.notify(f"the database was not deleted: {(result.stdout + result.stderr).strip()[-300:]}", severity="error")
        self.action_reload()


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
