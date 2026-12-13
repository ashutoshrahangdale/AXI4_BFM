"""Check sign-off docs against the evidence actually committed in this repo.

Two classes of documentation error are invisible in code review but decisive for
a reader who tries to check the work:

  1. A doc cites an evidence file that is not in the repository. Three phase
     transcripts were named as "retrieved from main" and were never uploaded;
     following those references leads to a 404 and nothing noticed.
  2. A doc states a coverage percentage that its own evidence does not support.
     A single wrong digit looks exactly like a right one.

This script closes both with no simulator and no network:

  Citation check - every backticked filename in a signed-off phase doc must
    exist in the tree, unless the same line records that it is absent.

  Coverage check - the comparison tables in docs/12 and docs/13 state four
    percentages per parameter profile. Each must equal the value derived from
    the committed closure archive.

The coverage check reproduces Questa's display semantics rather than
re-rounding. Questa truncates bin coverage to two decimals: a profile whose
bins are 369/397 is shown as 92.94%, not 92.95%. Rounding here would flag four
correct table cells as wrong, which is why the truncation is explicit.

Usage:
    python validation/evidence_check.py
"""
from __future__ import annotations

import math
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLOSURE_ZIP = ROOT / "phase5_closure_evidence.zip"

# Docs covering a completed phase with a sign-off statement. Docs 01-04 and 16
# are living documents describing the project rather than a moment in it.
SIGNED_OFF_DOCS = [
    "05_questa_and_test_matrix.md",
    "06_results_and_review.md",
    "07_phase0_gap_analysis.md",
    "08_phase1_change_log.md",
    "08_phase2_master_recovery.md",
    "09_phase1_coverage_closure.md",
    "10_phase3_master_ingress_backpressure.md",
    "11_phase4_parameterization_closure.md",
    "12_phase5_functional_coverage_closure.md",
    "13_phase5_current_main_signoff.md",
]

FILE_EXTENSIONS = {
    ".txt", ".ps1", ".py", ".sv", ".svh", ".zip", ".do", ".ucdb", ".md",
    ".f", ".cmd", ".log", ".wlf", ".ini",
}

# Paths a doc names as somewhere a run writes, or that live inside the ZIP or a
# UVM install, rather than files expected in the tree.
GENERATED_AT_RUNTIME = {
    "all_merged.txt", "coverage.txt", "coverage.ucdb",
    "negative_merged.txt", "positive_merged.txt", "positive_merged.ucdb",
    "uvm_pkg.sv", "uvm_macros.svh",
    "MANIFEST.txt",
    # Per-run artifacts written under sim/questa/<profile>/<tag>/ and described
    # in the docs as directory contents, not as repository files.
    "transcript.log", "waves.wlf", "coverage_merge.log",
    "coverage_report.log", "negative_coverage_merge.log",
    "negative_coverage_report.log", "all_coverage_merge.log",
    "all_coverage_report.log",
}

# A citation is exempt when the line says, in words, that the file is not here.
# The wording is checked rather than trusted: a line that merely claims a file
# exists cannot silence the check, only an explicit statement of absence can.
ABSENCE_MARKERS = (
    "never uploaded", "not uploaded", "never committed",
    "was never stored", "is not stored",
    "no longer in the repository", "was not retrieved",
)

CITATION = re.compile(r"`([A-Za-z0-9_./\\-]+(\.[A-Za-z0-9]+))`")
TYPE_ROW = re.compile(r"^\s*TYPE\s+(/\S+?)/(\w+)\s")
BINS_ROW = re.compile(r"^\s*covered/total bins:\s*(\d+)\s+(\d+)")
TOTAL_GROUPS = re.compile(r"TOTAL COVERGROUP COVERAGE:\s*([0-9.]+)%")
PROFILE_CELL = re.compile(r"ADDR=\s*(\d+),\s*ID=\s*(\d+),\s*USER=\s*(\d+)")
# A table cell is either one value ("98.18%") or a range across data widths
# ("92.94-93.67%") with a single trailing percent sign. Both forms must parse,
# or the range columns are skipped in silence and the check passes while
# verifying only half of every row.
PERCENT_CELL = re.compile(
    r"^\s*(\d+\.\d{2})\s*"
    r"(?:[-\u2013]\s*(\d+\.\d{2}))?\s*%\s*$")


def truncate(value: float) -> float:
    """Truncate to two decimals, matching how Questa prints a coverage figure."""
    return math.floor(value * 100.0) / 100.0


def tracked_filenames() -> set[str]:
    names: set[str] = set()
    for path in ROOT.rglob("*"):
        if path.is_file() and ".git" not in path.parts:
            names.add(path.name)
    return names


def check_citations(names: set[str]) -> list[str]:
    problems: list[str] = []
    for doc in SIGNED_OFF_DOCS:
        path = ROOT / "docs" / doc
        if not path.is_file():
            problems.append(f"docs/{doc}: signed-off doc is missing")
            continue
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if any(marker in line for marker in ABSENCE_MARKERS):
                continue
            for match in CITATION.finditer(line):
                base = re.split(r"[\\/]", match.group(1))[-1]
                if match.group(2).lower() not in FILE_EXTENSIONS:
                    continue
                if base in GENERATED_AT_RUNTIME or base in names:
                    continue
                problems.append(f"docs/{doc}:{lineno}: cites absent file {match.group(1)}")
    return problems


def read_profiles() -> dict[tuple[int, int, int, int], dict]:
    """Per-profile measurements from the committed archive.

    The report prints every covergroup TYPE block twice, so a TYPE name is
    recorded only on first sight; counting both copies doubles every total.
    """
    if not CLOSURE_ZIP.is_file():
        raise SystemExit(f"missing closure archive: {CLOSURE_ZIP}")

    profiles: dict[tuple[int, int, int, int], dict] = {}
    with zipfile.ZipFile(CLOSURE_ZIP) as archive:
        for entry in archive.namelist():
            match = re.fullmatch(
                r"Loopback_d(\d+)_a(\d+)_i(\d+)_u(\d+)[\\/]"
                r"(positive_merged|all_merged)\.txt", entry)
            if not match:
                continue
            key = tuple(int(part) for part in match.groups()[:4])
            report = match.group(5)
            text = archive.read(entry).decode("utf-8", "replace").replace("\r", "")

            groups: dict[str, tuple[int, int]] = {}
            current = None
            for line in text.splitlines():
                row = TYPE_ROW.match(line)
                if row:
                    current = row.group(2)
                    continue
                row = BINS_ROW.match(line)
                if row and current and current not in groups:
                    groups[current] = (int(row.group(1)), int(row.group(2)))

            covered = sum(hit for hit, _ in groups.values())
            total = sum(size for _, size in groups.values())
            header = TOTAL_GROUPS.search(text)
            profiles.setdefault(key, {})[report] = {
                "groups": float(header.group(1)) if header else None,
                "bins": truncate(100.0 * covered / total) if total else None,
            }
            # key is (data, addr, id, user); the comparison tables group by
            # everything except data width.
            profiles[key]["profile"] = key[1:]
    return profiles


def check_tables(profiles: dict) -> list[str]:
    problems: list[str] = []
    for doc in ("12_phase5_functional_coverage_closure.md",
                "13_phase5_current_main_signoff.md"):
        path = ROOT / "docs" / doc
        if not path.is_file():
            continue
        rows_checked = 0
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if not line.lstrip().startswith("|"):
                continue
            cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
            profile = PROFILE_CELL.search(cells[0]) if cells else None
            if not profile or len(cells) < 6:
                continue
            key = tuple(int(part) for part in profile.groups())
            if not any(profiles[k]["profile"] == key for k in profiles):
                problems.append(
                    f"docs/{doc}:{lineno}: no evidence for ADDR={key[0]} "
                    f"ID={key[1]} USER={key[2]}")
                continue
            rows_checked += 1

            # A table row covers all four data widths, so a cell states the range
            # across them. Collect the committed values for the same
            # (ADDR, ID, USER) profile and require the endpoints to agree.
            siblings = [k for k in profiles if profiles[k]["profile"] == key]
            width_values = {
                label: sorted({
                    value for k in siblings
                    if (value := profiles[k].get(report, {}).get(field)) is not None
                })
                for label, report, field in (
                    ("positive overall", "positive_merged", "groups"),
                    ("positive bins", "positive_merged", "bins"),
                    ("combined overall", "all_merged", "groups"),
                    ("combined bins", "all_merged", "bins"),
                )
            }

            for column, label in zip(cells[2:6],
                                     ("positive overall", "positive bins",
                                      "combined overall", "combined bins")):
                cell = PERCENT_CELL.match(column)
                if not cell:
                    continue
                low = float(cell.group(1))
                high = float(cell.group(2) or cell.group(1))
                observed = [v for v in width_values[label] if v is not None]
                if not observed:
                    problems.append(
                        f"docs/{doc}:{lineno}: no {label} evidence for profile {key}")
                    continue
                if abs(min(observed) - low) > 0.006 or abs(max(observed) - high) > 0.006:
                    problems.append(
                        f"docs/{doc}:{lineno}: {label} states {low:.2f}-{high:.2f}% "
                        f"but evidence gives {min(observed):.2f}-{max(observed):.2f}%")
        if rows_checked == 0:
            problems.append(f"docs/{doc}: found no coverage comparison rows to check")
    return problems


def main() -> int:
    names = tracked_filenames()
    citation_problems = check_citations(names)

    profiles = read_profiles()
    table_problems = check_tables(profiles)

    print(f"closure profiles read: {len(profiles)}")
    print(f"citation problems:     {len(citation_problems)}")
    print(f"coverage-table problems: {len(table_problems)}")

    for label, entries in sorted(profiles.items())[:1]:
        print(f"sample profile {label}: {entries}")

    problems = citation_problems + table_problems
    for problem in problems:
        print(f"  {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
