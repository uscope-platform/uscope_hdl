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

"""Times the fCore fuzzer with 1 to 12 jobs and plots how it scales, as an SVG so that nothing has to be installed."""

import argparse
import subprocess
import tempfile
import time
from pathlib import Path

repository = Path(__file__).resolve().parents[6]


def run(fuzzer, programs, jobs):
    """The seconds a run takes, into a database of its own that is thrown away"""
    with tempfile.TemporaryDirectory() as directory:
        command = [str(fuzzer), str(programs), f"--jobs={jobs}", f"--db={directory}/fuzz.sqlite"]
        start = time.perf_counter()
        result = subprocess.run(command, capture_output=True, text=True)
        elapsed = time.perf_counter() - start
    # the exit code is also not zero when programs diverge, the report is only there if all of them ran
    if "database:" not in result.stdout:
        raise SystemExit(f"the run with {jobs} jobs did not finish:\n{result.stdout}{result.stderr}")
    return elapsed


def plot(jobs, speedups, rates, title):
    """The speedup against the number of jobs, next to the ideal one, with the programs per second of each point"""
    width, height, left, right, top, bottom = 800, 500, 60, 20, 50, 50
    highest = jobs[-1]

    def x(n):
        return left + (n - 1) / max(highest - 1, 1) * (width - left - right)

    def y(speedup):
        return height - bottom - speedup / highest * (height - top - bottom)

    def text(at_x, at_y, label, anchor="middle"):
        return f'<text x="{at_x:.1f}" y="{at_y:.1f}" text-anchor="{anchor}">{label}</text>'

    def line(x1, y1, x2, y2, style):
        return f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" {style}/>'

    svg = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" font-family="sans-serif" font-size="12">',
           '<rect width="100%" height="100%" fill="white"/>', text(width / 2, 22, title),
           text(width / 2, height - 10, "jobs"), text(15, top - 12, "speedup", "start")]
    for n in range(0, highest + 1):
        svg += [line(left, y(n), width - right, y(n), 'stroke="#ddd"'), text(left - 8, y(n) + 4, n, "end")]
    svg += [text(x(n), height - bottom + 18, n) for n in jobs]
    svg.append(line(x(1), y(1), x(highest), y(highest), 'stroke="gray" stroke-dasharray="6 4"'))
    svg.append(text(x(highest) - 10, y(highest) + 4, "ideal", "end"))
    points = " ".join(f"{x(n):.1f},{y(s):.1f}" for n, s in zip(jobs, speedups))
    svg.append(f'<polyline points="{points}" fill="none" stroke="#1f77b4" stroke-width="2"/>')
    for n, speedup, rate in zip(jobs, speedups, rates):
        svg.append(f'<circle cx="{x(n):.1f}" cy="{y(speedup):.1f}" r="4" fill="#1f77b4"/>')
        svg.append(text(x(n), y(speedup) + 20, f"{rate:.0f}/s"))
    return "\n".join(svg + ["</svg>"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fuzzer", type=Path, default=repository / "build" / "fcore_fuzz")
    parser.add_argument("--programs", type=int, default=10000)
    parser.add_argument("--max-jobs", type=int, default=16)
    parser.add_argument("--output", type=Path, default=Path("fuzz_scaling.svg"))
    args = parser.parse_args()

    jobs = list(range(1, args.max_jobs + 1))
    seconds = []
    print("jobs   seconds  programs/s  speedup  efficiency")
    for n in jobs:
        seconds.append(run(args.fuzzer.resolve(), args.programs, n))
        speedup = seconds[0] / seconds[-1]
        print(f"{n:4}  {seconds[-1]:8.1f}  {args.programs / seconds[-1]:10.0f}  {speedup:7.2f}  {speedup / n:9.0%}", flush=True)

    speedups = [seconds[0] / s for s in seconds]
    rates = [args.programs / s for s in seconds]
    args.output.write_text(plot(jobs, speedups, rates, f"fcore_fuzz scaling, {args.programs} programs"))
    print(f"plot: {args.output.resolve()}")


if __name__ == "__main__":
    main()
