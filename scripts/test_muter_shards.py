#!/usr/bin/env python3

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("muter_shards.py")


def applied(line, outcome):
    return {
        "mutationPoint": {
            "mutationOperatorId": "RelationalOperatorReplacement",
            "filePath": "/tmp/x/Sources/IdleScreenCore/A.swift",
            "position": {"line": line, "column": 1, "utf8Offset": 0},
        },
        "mutationSnapshot": {"before": "a < b", "after": "a > b", "description": "x"},
        "testSuiteOutcome": outcome,
    }


def report(name, outcomes):
    return {
        "globalMutationScore": 0,
        "fileReports": [
            {
                "fileName": name,
                "mutationScore": 0,
                "appliedOperators": [applied(i + 1, o) for i, o in enumerate(outcomes)],
            }
        ],
    }


class MuterShardTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.root = Path(self.scratch.name)

    def run_script(self, *args):
        return subprocess.run(
            [sys.executable, "-I", str(SCRIPT), *args], capture_output=True, text=True
        )

    def write_core(self, sizes):
        core = self.root / "Sources/IdleScreenCore"
        (core / "Generated").mkdir(parents=True)
        for name, lines in sizes.items():
            (core / name).write_text("let x = 1\n" * lines)
        (core / "Generated/Gen.generated.swift").write_text("let g = 1\n" * 500)

    def test_matrix_covers_every_file_once_and_balances(self):
        self.write_core({"A.swift": 100, "B.swift": 60, "C.swift": 50,
                         "D.swift": 40, "IdleScreenCore.swift": 3})
        result = self.run_script("matrix", "--shards", "2", "--root", str(self.root))
        self.assertEqual(result.returncode, 0, result.stderr)
        include = json.loads(result.stdout)["include"]
        listed = [f for entry in include for f in entry["files"].split(",")]
        self.assertEqual(
            sorted(listed),
            [f"Sources/IdleScreenCore/{n}.swift" for n in "ABCD"],
        )
        self.assertEqual([e["shard"] for e in include], [1, 2])
        self.assertEqual(
            include[0]["files"],
            "Sources/IdleScreenCore/A.swift,Sources/IdleScreenCore/D.swift",
        )

    def test_matrix_never_makes_more_shards_than_files(self):
        self.write_core({"A.swift": 10, "B.swift": 10})
        result = self.run_script("matrix", "--shards", "8", "--root", str(self.root))
        self.assertEqual(len(json.loads(result.stdout)["include"]), 2)

    def test_matrix_fails_without_sources(self):
        result = self.run_script("matrix", "--shards", "2", "--root", str(self.root))
        self.assertNotEqual(result.returncode, 0)

    def test_pr_files_exist_in_the_real_tree(self):
        result = self.run_script("pr-files", "--root", str(SCRIPT.parent.parent))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(result.stdout.strip().startswith("Sources/IdleScreenCore/"))

    def test_summary_scores_and_lists_survivors_across_shards(self):
        first = self.root / "one.json"
        second = self.root / "two.json"
        first.write_text(json.dumps(report("A.swift", ["failed", "passed", "buildError"])))
        second.write_text(json.dumps(report("B.swift", ["runtimeError", "failed", "timeout"])))
        result = self.run_script("summary", str(first), str(second))
        self.assertEqual(result.returncode, 0, result.stderr)
        # 3 killed of 5 built mutants.
        self.assertIn("**60.0%** killed 3 of 5 built mutants", result.stdout)
        self.assertIn("| A.swift | 3 | 1 | 1 | 1 | 0 | 50.0% |", result.stdout)
        self.assertIn("| B.swift | 3 | 2 | 0 | 0 | 1 | 66.7% |", result.stdout)
        self.assertIn("- line 2, RelationalOperatorReplacement: `a < b` to `a > b`", result.stdout)

    def test_summary_fails_closed_on_bad_input(self):
        bad = self.root / "bad.json"
        bad.write_text("{")
        for args in ([str(bad)], [str(self.root / "missing.json")]):
            self.assertNotEqual(self.run_script("summary", *args).returncode, 0)
        wrong = self.root / "wrong.json"
        wrong.write_text(json.dumps({"fileReports": [{"fileName": "A.swift"}]}))
        self.assertNotEqual(self.run_script("summary", str(wrong)).returncode, 0)

    def test_summary_rejects_wrong_typed_containers(self):
        cases = {
            "files.json": {"fileReports": {}},
            "ops.json": {"fileReports": [{"fileName": "A.swift", "appliedOperators": {}}]},
            "ops_str.json": {"fileReports": [{"fileName": "A.swift", "appliedOperators": "x"}]},
        }
        for name, body in cases.items():
            path = self.root / name
            path.write_text(json.dumps(body))
            result = self.run_script("summary", str(path))
            self.assertNotEqual(result.returncode, 0, name)
            self.assertIn("must be a list", result.stderr, name)

    def test_summary_accepts_empty_lists(self):
        path = self.root / "empty.json"
        path.write_text(json.dumps({"fileReports": []}))
        self.assertEqual(self.run_script("summary", str(path)).returncode, 0)
        path.write_text(json.dumps(
            {"fileReports": [{"fileName": "A.swift", "appliedOperators": []}]}))
        self.assertEqual(self.run_script("summary", str(path)).returncode, 0)


if __name__ == "__main__":
    unittest.main()
