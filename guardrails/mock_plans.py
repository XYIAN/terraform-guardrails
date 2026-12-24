"""Saves the plans that `terraform test -json -verbose` prints, so policies can check them."""

from __future__ import annotations

import json
import sys
from collections.abc import Iterable
from pathlib import Path


class MockPlanError(Exception):
    pass


def read_plans(output: Iterable[str]) -> dict[str, dict]:
    plans: dict[str, dict] = {}
    status = None
    for message in map(json.loads, output):
        if message["type"] == "test_plan":
            changes = message["test_plan"].get("resource_changes")
            if not changes:
                raise MockPlanError(f"The plan of '{message['@testrun']}' changes nothing.")
            plans[message["@testrun"]] = {"resource_changes": changes}
        elif message["type"] == "test_summary":
            status = message["test_summary"]["status"]
    if status != "pass":
        raise MockPlanError("The tests did not pass.")
    if not plans:
        raise MockPlanError("The tests printed no plan.")
    return plans


def save_plans(plans: dict[str, dict], directory: Path) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    for run, plan in plans.items():
        (directory / f"{run}.json").write_text(json.dumps(plan, indent=2))


if __name__ == "__main__":
    save_plans(read_plans(sys.stdin), Path(sys.argv[1]))
