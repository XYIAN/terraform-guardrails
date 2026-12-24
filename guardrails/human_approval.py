"""Checks that GitHub will really wait for a person before a job in an environment starts.

GitHub creates a missing environment without any protection, so naming one proves nothing.
"""

from __future__ import annotations

import json
import sys

MISSING = ["It does not exist, or cannot be read."]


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
    return gaps


def find_branch_gaps(answer: dict) -> list[str]:
    """Reads the answer of GET .../environments/{name}/deployment-branch-policies."""
    allowed = [(policy["type"], policy["name"]) for policy in answer.get("branch_policies", [])]
    if allowed != [("branch", "main")]:
        return ["It accepts runs from other branches than main."]
    return []


def main() -> int:
    """Reads three answers: the apply environment, its branches, the branches of the plan one.

    An answer is null when GitHub refused the request.
    """
    environment, apply_branches, plan_branches = map(json.loads, sys.stdin)
    gaps = {
        "apply": MISSING
        if environment is None or apply_branches is None
        else find_gaps(environment) + find_branch_gaps(apply_branches),
        "plan": MISSING if plan_branches is None else find_branch_gaps(plan_branches),
    }
    for name, found in gaps.items():
        for gap in found:
            print(f"The environment for the {name} job is not protected. {gap}", file=sys.stderr)
    return 1 if any(gaps.values()) else 0


if __name__ == "__main__":
    sys.exit(main())
