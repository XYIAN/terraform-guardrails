import copy
import json
import subprocess
import sys
import unittest

from guardrails.human_approval import find_gaps

PROTECTED = {
    "name": "prod",
    "can_admins_bypass": False,
    "deployment_branch_policy": {"protected_branches": False, "custom_branch_policies": True},
    "protection_rules": [
        {"type": "branch_policy"},
        {
            "type": "required_reviewers",
            "prevent_self_review": True,
            "reviewers": [{"type": "User", "reviewer": {"login": "a-person"}}],
        },
    ],
}


class FindGapsTest(unittest.TestCase):
    def setUp(self):
        self.environment = copy.deepcopy(PROTECTED)
        self.reviewers = self.environment["protection_rules"][1]

    def test_finds_nothing_wrong_with_a_protected_environment(self):
        self.assertEqual(find_gaps(self.environment), [])

    def test_refuses_an_environment_that_nobody_has_to_approve(self):
        self.environment["protection_rules"] = []
        self.assertIn("It has no required reviewers.", find_gaps(self.environment))

    def test_refuses_an_empty_list_of_reviewers(self):
        self.reviewers["reviewers"] = []
        self.assertIn("It has no required reviewers.", find_gaps(self.environment))

    def test_refuses_approval_by_whoever_started_the_run(self):
        self.reviewers["prevent_self_review"] = False
        self.assertEqual(find_gaps(self.environment), ["People can approve their own run."])

    def test_refuses_a_way_around_the_rules_for_administrators(self):
        self.environment["can_admins_bypass"] = True
        self.assertEqual(find_gaps(self.environment), ["Administrators can skip the approval."])

    def test_refuses_runs_from_any_branch(self):
        self.environment["deployment_branch_policy"] = None
        self.assertEqual(find_gaps(self.environment), ["It accepts runs from any branch."])

    def test_treats_missing_information_as_a_gap(self):
        self.assertEqual(len(find_gaps({"name": "prod"})), 3)


class CommandLineTest(unittest.TestCase):
    """The apply workflow only sees the exit code."""

    def exit_code(self, answer: str) -> int:
        command = [sys.executable, "-B", "-m", "guardrails.human_approval"]
        return subprocess.run(command, input=answer, text=True, capture_output=True).returncode

    def test_succeeds_only_for_a_protected_environment(self):
        self.assertEqual(self.exit_code(json.dumps(PROTECTED)), 0)
        self.assertNotEqual(self.exit_code(json.dumps({"name": "prod"})), 0)

    def test_fails_when_github_gave_no_answer(self):
        self.assertNotEqual(self.exit_code(""), 0)
