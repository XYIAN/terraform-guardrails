import copy
import json
import subprocess
import sys
import unittest

from guardrails.human_approval import find_branch_gaps, find_gaps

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

ONLY_MAIN = {"total_count": 1, "branch_policies": [{"name": "main", "type": "branch"}]}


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

    def test_treats_missing_information_as_a_gap(self):
        self.assertEqual(len(find_gaps({"name": "prod"})), 2)


class FindBranchGapsTest(unittest.TestCase):
    def test_accepts_only_the_main_branch(self):
        self.assertEqual(find_branch_gaps(ONLY_MAIN), [])
        for policies in [
            [],
            [{"name": "*", "type": "branch"}],
            [{"name": "main", "type": "tag"}],
            [{"name": "main", "type": "branch"}, {"name": "release/*", "type": "branch"}],
        ]:
            with self.subTest(policies):
                gaps = find_branch_gaps({"branch_policies": policies})
                self.assertEqual(gaps, ["It accepts runs from other branches than main."])

    def test_treats_missing_information_as_a_gap(self):
        self.assertEqual(len(find_branch_gaps({"message": "Not Found"})), 1)


class CommandLineTest(unittest.TestCase):
    """The apply workflow only sees the exit code."""

    def run_check(self, *answers) -> subprocess.CompletedProcess:
        command = [sys.executable, "-B", "-m", "guardrails.human_approval"]
        stdin = "\n".join(map(json.dumps, answers))
        return subprocess.run(command, input=stdin, text=True, capture_output=True)

    def exit_code(self, *answers) -> int:
        return self.run_check(*answers).returncode

    def test_succeeds_only_when_both_environments_are_protected(self):
        self.assertEqual(self.exit_code(PROTECTED, ONLY_MAIN, ONLY_MAIN), 0)
        self.assertNotEqual(self.exit_code({"name": "prod"}, ONLY_MAIN, ONLY_MAIN), 0)
        self.assertNotEqual(self.exit_code(PROTECTED, {}, ONLY_MAIN), 0)
        self.assertNotEqual(self.exit_code(PROTECTED, ONLY_MAIN, {}), 0)

    def test_fails_when_github_gave_no_answer(self):
        self.assertNotEqual(self.exit_code(), 0)
        self.assertNotEqual(self.exit_code(PROTECTED, ONLY_MAIN), 0)

    def test_tells_a_person_that_an_environment_is_missing(self):
        result = self.run_check(None, None, None)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stderr.count("It does not exist, or cannot be read."), 2)
        self.assertNotIn("Traceback", result.stderr)
        self.assertEqual(self.exit_code(PROTECTED, ONLY_MAIN, None), 1)
        self.assertNotIn("Traceback", self.run_check(PROTECTED, None, ONLY_MAIN).stderr)
