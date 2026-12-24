import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
SETTINGS = json.loads((PROJECT / ".claude" / "settings.json").read_text())
BLOCKED = 2


def configured_hook() -> dict:
    [entry] = SETTINGS["hooks"]["PreToolUse"]
    [hook] = entry["hooks"]
    return entry | hook


def run_hook(stdin: str) -> subprocess.CompletedProcess:
    """Starts the hook the way the settings file tells Claude Code to start it."""
    hook = configured_hook()
    words = [hook["command"], *hook["args"]]
    return subprocess.run(
        [word.replace("${CLAUDE_PROJECT_DIR}", str(PROJECT)) for word in words],
        input=stdin,
        capture_output=True,
        text=True,
        cwd=tempfile.gettempdir(),
        env={"PATH": str(Path(sys.executable).parent), "CLAUDE_PROJECT_DIR": str(PROJECT)},
    )


def run_hook_for(command: str, directory: Path = PROJECT) -> subprocess.CompletedProcess:
    call = {"tool_name": "Bash", "cwd": str(directory), "tool_input": {"command": command}}
    return run_hook(json.dumps(call))


class HookTest(unittest.TestCase):
    def test_blocks_apply_and_tells_the_agent_what_to_do(self):
        result = run_hook_for("cd environments/prod && terraform apply -auto-approve")
        self.assertEqual(result.returncode, BLOCKED)
        self.assertIn("terraform apply", result.stderr)
        self.assertIn("AGENTS.md", result.stderr)

    def test_lets_a_safe_command_through_without_a_word(self):
        result = run_hook_for("terraform validate")
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "", ""))

    def test_blocks_a_test_that_starts_outside_the_project(self):
        self.assertEqual(run_hook_for("terraform test", Path("/tmp")).returncode, BLOCKED)

    def test_blocks_when_it_cannot_read_its_input(self):
        for stdin in ["", "not json", "{}", '{"tool_input": {}}', '{"tool_input": {"command": 1}}']:
            with self.subTest(stdin):
                self.assertEqual(run_hook(stdin).returncode, BLOCKED)


class SettingsTest(unittest.TestCase):
    def test_runs_the_hook_for_every_shell_command_and_blocks_if_it_breaks(self):
        hook = configured_hook()
        self.assertEqual(hook["matcher"], "Bash|Monitor|PowerShell")
        self.assertEqual(hook["type"], "command")
        self.assertEqual(hook["onFailure"], "block")

    def test_denies_the_dangerous_commands_without_the_hook_too(self):
        denied = SETTINGS["permissions"]["deny"]
        for command in ["apply", "destroy", "import", "state", "force-unlock", "taint", "plan"]:
            with self.subTest(command):
                self.assertIn(f"Bash(terraform {command} *)", denied)
        for tool in ["aws", "az", "azd"]:
            with self.subTest(tool):
                self.assertIn(f"Bash({tool} *)", denied)

    def test_never_allows_or_bypasses_anything(self):
        permissions = SETTINGS["permissions"]
        self.assertNotIn("allow", permissions)
        self.assertEqual(permissions["disableBypassPermissionsMode"], "disable")

    def test_asks_a_person_before_the_guardrails_change(self):
        asks = SETTINGS["permissions"]["ask"]
        for path in [".claude", ".github", "guardrails", "policy", "scripts"]:
            with self.subTest(path):
                self.assertIn(f"Edit(/{path}/**)", asks)
        for path in ["AGENTS.md", "CLAUDE.md", "mise.toml", ".trivyignore.yaml"]:
            with self.subTest(path):
                self.assertIn(f"Edit(/{path})", asks)

    def test_hides_azure_credentials_from_commands(self):
        """Without this, the Azure provider uses the login of the person at this computer."""
        environment = SETTINGS["env"]
        self.assertEqual(environment["ARM_USE_CLI"], "false")
        self.assertEqual(environment["AZURE_CONFIG_DIR"], "/dev/null")
        for name in ["ARM_CLIENT_ID", "ARM_CLIENT_SECRET", "ARM_ACCESS_KEY", "ARM_SAS_TOKEN"]:
            with self.subTest(name):
                self.assertEqual(environment[name], "")

    def test_hides_aws_credentials_from_commands(self):
        environment = SETTINGS["env"]
        self.assertEqual(environment["AWS_SHARED_CREDENTIALS_FILE"], "/dev/null")
        self.assertEqual(environment["AWS_CONFIG_FILE"], "/dev/null")
        self.assertEqual(environment["AWS_EC2_METADATA_DISABLED"], "true")
        for name in ["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_SESSION_TOKEN"]:
            with self.subTest(name):
                self.assertEqual(environment[name], "")
