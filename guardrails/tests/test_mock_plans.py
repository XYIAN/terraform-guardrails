from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from guardrails.mock_plans import MockPlanError, read_plans, save_plans


def line(kind: str, **fields: object) -> str:
    return json.dumps({"type": kind, **fields}) + "\n"


def plan_line(run: str, address: str) -> str:
    plan = {"resource_changes": [{"address": address}], "provider_schemas": {"large": True}}
    return line("test_plan", **{"@testrun": run, "test_plan": plan})


PASSED = line("test_summary", test_summary={"status": "pass"})
FAILED = line("test_summary", test_summary={"status": "fail"})


class ReadPlansTest(unittest.TestCase):
    def test_returns_what_each_run_would_change(self):
        output = [line("version"), plan_line("first", "a.b"), plan_line("second", "c.d"), PASSED]
        self.assertEqual(
            read_plans(output),
            {
                "first": {"resource_changes": [{"address": "a.b"}]},
                "second": {"resource_changes": [{"address": "c.d"}]},
            },
        )

    def test_refuses_output_that_proves_nothing(self):
        for reason, output in {
            "no plans": [PASSED],
            "failed tests": [plan_line("first", "a.b"), FAILED],
            "cut off": [plan_line("first", "a.b")],
            "empty plan": [line("test_plan", **{"@testrun": "x", "test_plan": {}}), PASSED],
        }.items():
            with self.subTest(reason), self.assertRaises(MockPlanError):
                read_plans(output)


class SavePlansTest(unittest.TestCase):
    def test_writes_one_file_for_each_run(self):
        with tempfile.TemporaryDirectory() as name:
            directory = Path(name) / "plans"
            save_plans({"first": {"resource_changes": []}}, directory)
            self.assertEqual(
                json.loads((directory / "first.json").read_text()), {"resource_changes": []}
            )
