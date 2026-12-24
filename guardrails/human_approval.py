"""Checks that GitHub will really wait for a person before a job in an environment starts.

GitHub creates a missing environment without any protection, so naming one proves nothing.
"""

from __future__ import annotations

import json
import sys


def find_gaps(environment: dict) -> list[str]:
    """Reads the answer of GET /repos/{owner}/{repo}/environments/{name}."""
    gaps = []
    rules = environment.get("protection_rules", [])
    approval = next((rule for rule in rules if rule["type"] == "required_reviewers"), {})
    if not approval.get("reviewers"):
        gaps.append("It has no required reviewers.")
    elif not approval.get("prevent_self_review"):
        gaps.append("People can approve their own run.")
    if environment.get("can_admins_bypass", True):
        gaps.append("Administrators can skip the approval.")
    if not environment.get("deployment_branch_policy"):
        gaps.append("It accepts runs from any branch.")
    return gaps


if __name__ == "__main__":
    found = find_gaps(json.load(sys.stdin))
    for gap in found:
        print(f"This environment is not protected. {gap}", file=sys.stderr)
    sys.exit(1 if found else 0)
