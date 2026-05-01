#!/usr/bin/env python3
"""Check Gaussian jobs in log files or JUSTUS result archives.

The old version assumed that plain ``*.log`` files were present in the current
directory. On JUSTUS, this project stores the Gaussian ``*.log`` files inside
the ``*.tgz`` archives produced by ``subg16.sbatch`` while the visible ``*.out``
files are Slurm wrapper logs. This script scans those archives directly.

How to use
----------
Go to the Gaussian job directory you want to check, then run the script from
your home scripts folder:

    python ~/skripte/gauss_check.py

By default, the script checks the directory where you executed the command
(``pwd``), not the directory where this script is stored.
It expects 4 Gaussian "Normal termination" lines per job, which matches the
current OPT/FREQ + two single-point workflow.

Flagged jobs are moved by default:

* jobs with the wrong number of normal terminations go to ``term_error/``
* jobs with a lowest frequency <= 0 go to ``imag/``

The matching ``.tgz`` archive, ``.com`` input, and Slurm ``.out`` file are moved
together when they exist.

Successful jobs are collected in ``ok/``. For standalone ``.log`` files, the
``.log`` file is moved there. For JUSTUS ``.tgz`` archives, the Gaussian
``.log`` file is extracted into ``ok/`` because it lives inside the archive.

Useful options:

    python ~/skripte/gauss_check.py --dry-run
    python ~/skripte/gauss_check.py --expected-normal 3
    python ~/skripte/gauss_check.py gaussian/specific_job.tgz
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
import tarfile
from dataclasses import dataclass
from pathlib import Path


EXPECTED_NORMAL_TERMINATIONS = 4
FREQUENCY_RE = re.compile(r"Frequencies --\s+(.+)")
OUTPUT_DIRECTORIES = {"imag", "ok", "term_error"}


@dataclass
class GaussianJob:
    source: Path
    log_name: str
    text: str
    archive: bool = False

    @property
    def stem(self) -> str:
        if self.archive:
            return archive_stem(self.source)
        return self.source.stem


@dataclass
class CheckResult:
    job: GaussianJob
    normal_terminations: int
    lowest_frequency: float | None
    expected_normal_terminations: int

    @property
    def has_termination_error(self) -> bool:
        return self.normal_terminations != self.expected_normal_terminations

    @property
    def has_imaginary_frequency(self) -> bool:
        return self.lowest_frequency is not None and self.lowest_frequency <= 0.0


def archive_stem(path: Path) -> str:
    name = path.name
    if name.endswith(".tar.gz"):
        return name[:-7]
    if name.endswith(".tgz"):
        return name[:-4]
    return path.stem


def read_text(path: Path) -> str:
    return path.read_text(errors="replace")


def read_archive_log(path: Path) -> GaussianJob | None:
    try:
        with tarfile.open(path, "r:gz") as archive:
            log_members = [
                member
                for member in archive.getmembers()
                if member.isfile() and member.name.endswith(".log")
            ]
            if not log_members:
                print(f"[WARN] {path}: archive contains no .log file")
                return None
            if len(log_members) > 1:
                names = ", ".join(member.name for member in log_members)
                print(f"[WARN] {path}: multiple .log files found; using {names}")
            member = log_members[0]
            extracted = archive.extractfile(member)
            if extracted is None:
                print(f"[WARN] {path}: could not read {member.name}")
                return None
            text = extracted.read().decode(errors="replace")
            return GaussianJob(path, member.name, text, archive=True)
    except (tarfile.TarError, OSError) as exc:
        print(f"[WARN] {path}: could not read archive: {exc}")
        return None


def is_in_output_directory(path: Path, root: Path) -> bool:
    try:
        relative = path.relative_to(root)
    except ValueError:
        return False
    return any(part in OUTPUT_DIRECTORIES for part in relative.parts[:-1])


def find_jobs(paths: list[Path]) -> list[GaussianJob]:
    jobs: list[GaussianJob] = []
    seen: set[Path] = set()

    for path in paths:
        if path.is_dir():
            root = path.resolve()
            candidates = sorted(
                candidate
                for candidate in (
                    list(path.rglob("*.log"))
                    + list(path.rglob("*.tgz"))
                    + list(path.rglob("*.tar.gz"))
                )
                if not is_in_output_directory(candidate.resolve(), root)
            )
        else:
            candidates = [path]

        for candidate in candidates:
            candidate = candidate.resolve()
            if candidate in seen:
                continue
            seen.add(candidate)

            if candidate.suffix == ".log":
                jobs.append(GaussianJob(candidate, candidate.name, read_text(candidate)))
            elif candidate.name.endswith((".tgz", ".tar.gz")):
                job = read_archive_log(candidate)
                if job is not None:
                    jobs.append(job)

    return jobs


def count_normal_terminations(text: str) -> int:
    return text.count("Normal termination")


def lowest_frequency(text: str) -> float | None:
    frequencies: list[float] = []
    for line in text.splitlines():
        match = FREQUENCY_RE.search(line)
        if not match:
            continue
        for value in match.group(1).split():
            try:
                frequencies.append(float(value))
            except ValueError:
                pass
    if not frequencies:
        return None
    return min(frequencies)


def check_job(job: GaussianJob, expected_normal_terminations: int) -> CheckResult:
    return CheckResult(
        job=job,
        normal_terminations=count_normal_terminations(job.text),
        lowest_frequency=lowest_frequency(job.text),
        expected_normal_terminations=expected_normal_terminations,
    )


def related_files(job: GaussianJob) -> list[Path]:
    directory = job.source.parent
    stem = job.stem
    files = [job.source]

    for candidate in [
        directory / f"{stem}.com",
        *sorted(directory.glob(f"{stem}.*.out")),
    ]:
        if candidate.exists() and candidate not in files:
            files.append(candidate)

    return files


def move_related_files(job: GaussianJob, destination_name: str) -> None:
    destination = job.source.parent / destination_name
    destination.mkdir(exist_ok=True)

    for source in related_files(job):
        target = destination / source.name
        if target.exists():
            print(f"[WARN] {target} already exists; leaving {source} in place")
            continue
        shutil.move(str(source), str(target))


def collect_successful_log(job: GaussianJob) -> None:
    destination = job.source.parent / "ok"
    destination.mkdir(exist_ok=True)
    target = destination / Path(job.log_name).name

    if target.exists():
        print(f"[WARN] {target} already exists; leaving successful log in place")
        return

    if job.archive:
        target.write_text(job.text)
        return

    if job.source.resolve() == target.resolve():
        return
    shutil.move(str(job.source), str(target))


def print_result(result: CheckResult) -> None:
    status: list[str] = []
    if result.has_termination_error:
        status.append(
            f"termination={result.normal_terminations}/"
            f"{result.expected_normal_terminations}"
        )
    if result.has_imaginary_frequency:
        status.append(f"imaginary={result.lowest_frequency:.4f}")
    if not status:
        status.append("ok")

    frequency = (
        "n/a"
        if result.lowest_frequency is None
        else f"{result.lowest_frequency:.4f}"
    )
    print(
        f"{result.job.source}: {', '.join(status)} "
        f"(lowest_frequency={frequency})"
    )


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Check Gaussian logs and JUSTUS .tgz result archives."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Files or directories to scan recursively. Default: current working directory.",
    )
    parser.add_argument(
        "--expected-normal",
        type=int,
        default=EXPECTED_NORMAL_TERMINATIONS,
        help="Expected count of 'Normal termination' lines per job. Default: 4.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Only print the report; do not move flagged jobs.",
    )
    parser.add_argument(
        "--move",
        action="store_true",
        help=argparse.SUPPRESS,
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    paths = args.paths or [Path.cwd()]
    jobs = find_jobs(paths)

    if not jobs:
        print("[INFO] No .log files or .tgz/.tar.gz result archives found.")
        return 0

    results = [check_job(job, args.expected_normal) for job in jobs]
    term_errors = [result for result in results if result.has_termination_error]
    imaginary = [
        result
        for result in results
        if not result.has_termination_error and result.has_imaginary_frequency
    ]
    ok = [
        result
        for result in results
        if not result.has_termination_error and not result.has_imaginary_frequency
    ]

    print(f"Examined {len(results)} Gaussian job(s).")
    print(f"OK: {len(ok)}")
    print(f"Termination errors: {len(term_errors)}")
    print(f"Imaginary frequencies: {len(imaginary)}")
    print()

    for result in results:
        print_result(result)

    if args.dry_run:
        print("\nDry-run mode. No files were moved or written.")
    else:
        for result in ok:
            collect_successful_log(result.job)
        for result in term_errors:
            move_related_files(result.job, "term_error")
        for result in imaginary:
            move_related_files(result.job, "imag")
        if term_errors or imaginary or ok:
            print("\nMoved or collected checked jobs.")
        else:
            print("\nNo checked jobs to move or collect.")

    return 1 if term_errors or imaginary else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
