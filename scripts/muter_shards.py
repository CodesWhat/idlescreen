#!/usr/bin/env python3
"""Shard Sources/IdleScreenCore for Muter and combine the shard reports.

  muter_shards.py matrix --shards N   JSON for a GitHub Actions matrix
  muter_shards.py pr-files            the small file list for pull request runs
  muter_shards.py summary REPORT...   Markdown score, counts and survivors

Muter skips the `exclude` list of muter.conf.yml when --files-to-mutate is
given, so the exclusions live here too and the file list is built from the
tree on every run. Reports are Muter's `--format json` output. A missing,
unreadable or malformed report fails closed.
"""

import argparse
import json
import sys
from pathlib import Path

CORE_DIR = Path("Sources/IdleScreenCore")
# Same exclusions as muter.conf.yml: generated and empty files carry no logic.
EXCLUDED_DIRS = {"Generated"}
EXCLUDED_FILES = {"IdleScreenCore.swift"}
# Small pure-logic files, so a pull request check finishes in minutes.
PR_FILES = [
    "SavedLook.swift",
    "SaverActivationPolicy.swift",
    "SceneLibrary.swift",
]

KILLED = {"failed", "runtimeError"}
SURVIVED = {"passed"}


class ReportError(ValueError):
    pass


def core_files(root):
    """Return (path, line_count) for every mutable Core file, sorted by path."""
    found = []
    for path in sorted((root / CORE_DIR).rglob("*.swift")):
        relative = path.relative_to(root / CORE_DIR)
        if path.name in EXCLUDED_FILES or EXCLUDED_DIRS & set(relative.parts[:-1]):
            continue
        found.append((CORE_DIR / relative, len(path.read_text("utf-8").splitlines())))
    return found


def split(files, shards):
    """Greedy longest-first split by line count, a stand-in for mutant count."""
    if shards < 1:
        raise ValueError("shards must be at least 1")
    shards = min(shards, len(files))
    bins = [{"lines": 0, "files": []} for _ in range(shards)]
    for path, lines in sorted(files, key=lambda item: (-item[1], str(item[0]))):
        target = min(bins, key=lambda entry: (entry["lines"], len(entry["files"])))
        target["lines"] += lines
        target["files"].append(str(path))
    return [
        {"shard": index + 1, "files": ",".join(sorted(entry["files"]))}
        for index, entry in enumerate(bins)
    ]


def load_report(path):
    try:
        report = json.loads(Path(path).read_text("utf-8"))
        files = report["fileReports"]
        if not isinstance(files, list):
            raise TypeError("fileReports must be a list")
        for file_report in files:
            file_report["fileName"]
            operators = file_report["appliedOperators"]
            if not isinstance(operators, list):
                raise TypeError(
                    f"appliedOperators must be a list in {file_report['fileName']}"
                )
            for applied in operators:
                applied["testSuiteOutcome"]
                applied["mutationPoint"]["position"]["line"]
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise ReportError(f"{path}: not a Muter JSON report ({error})") from error
    return files


def score(killed, build_errors, total):
    """Muter's own formula: killed over every mutant that built."""
    built = total - build_errors
    return 0.0 if built <= 0 else 100.0 * killed / built


def summarize(report_paths):
    if not report_paths:
        raise ReportError("no Muter reports were given")
    files = {}
    for path in report_paths:
        for file_report in load_report(path):
            files.setdefault(file_report["fileName"], []).extend(
                file_report["appliedOperators"]
            )

    rows = []
    survivors = {}
    totals = {"total": 0, "killed": 0, "survived": 0, "build": 0, "other": 0}
    for name in sorted(files):
        applied = files[name]
        outcomes = [item["testSuiteOutcome"] for item in applied]
        row = {
            "file": name,
            "total": len(outcomes),
            "killed": sum(outcome in KILLED for outcome in outcomes),
            "survived": sum(outcome in SURVIVED for outcome in outcomes),
            "build": outcomes.count("buildError"),
        }
        row["other"] = row["total"] - row["killed"] - row["survived"] - row["build"]
        row["score"] = score(row["killed"], row["build"], row["total"])
        rows.append(row)
        for key in totals:
            totals[key] += row[key]
        survivors[name] = sorted(
            (
                item["mutationPoint"]["position"]["line"],
                item["mutationPoint"].get("mutationOperatorId", "?"),
                item.get("mutationSnapshot", {}).get("before", ""),
                item.get("mutationSnapshot", {}).get("after", ""),
            )
            for item in applied
            if item["testSuiteOutcome"] in SURVIVED
        )
    totals["score"] = score(totals["killed"], totals["build"], totals["total"])
    return rows, survivors, totals


def code(text):
    return "`" + text.replace("`", "'").replace("\n", " ").strip() + "`"


def render(rows, survivors, totals):
    lines = [
        "## Muter mutation score",
        "",
        f"**{totals['score']:.1f}%** killed {totals['killed']} of "
        f"{totals['total'] - totals['build']} built mutants. "
        f"Survived {totals['survived']}, build errors {totals['build']}, "
        f"timed out or skipped {totals['other']}.",
        "",
        "| File | Mutants | Killed | Survived | Build errors | Other | Score |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for row in rows:
        lines.append(
            f"| {row['file']} | {row['total']} | {row['killed']} | {row['survived']} "
            f"| {row['build']} | {row['other']} | {row['score']:.1f}% |"
        )
    lines += ["", "### Survivors", ""]
    any_survivor = False
    for name in sorted(survivors):
        if not survivors[name]:
            continue
        any_survivor = True
        lines += [f"<details><summary>{name} ({len(survivors[name])})</summary>", ""]
        for line, operator, before, after in survivors[name]:
            change = f": {code(before)} to {code(after)}" if before or after else ""
            lines.append(f"- line {line}, {operator}{change}")
        lines += ["", "</details>", ""]
    if not any_survivor:
        lines += ["No mutant survived.", ""]
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    matrix = commands.add_parser("matrix")
    matrix.add_argument("--shards", type=int, required=True)
    matrix.add_argument("--root", type=Path, default=Path("."))
    pr_files = commands.add_parser("pr-files")
    pr_files.add_argument("--root", type=Path, default=Path("."))
    summary = commands.add_parser("summary")
    summary.add_argument("reports", nargs="+", type=Path)
    args = parser.parse_args(argv)

    try:
        if args.command == "matrix":
            files = core_files(args.root)
            if not files:
                raise ValueError(f"no Swift files under {args.root / CORE_DIR}")
            print(json.dumps({"include": split(files, args.shards)}, separators=(",", ":")))
        elif args.command == "pr-files":
            missing = [n for n in PR_FILES if not (args.root / CORE_DIR / n).is_file()]
            if missing:
                raise ValueError(f"PR_FILES names missing files: {', '.join(missing)}")
            print(",".join(str(CORE_DIR / name) for name in PR_FILES))
        else:
            print(render(*summarize(args.reports)))
    except (ValueError, ReportError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
