import re
import tempfile
import unittest
from pathlib import Path

from guardrails.command_policy import find_violation

PROJECT = Path(__file__).resolve().parents[2]


def commands_under(heading: str) -> list[str]:
    section = (PROJECT / "AGENTS.md").read_text().split(f"## {heading}\n")[1].split("\n## ")[0]
    return re.findall(r"^\| `([^`]+)` \|", section, flags=re.MULTILINE)


class AgentsFileTest(unittest.TestCase):
    """AGENTS.md is the specification: what it lists is what the policy does."""

    def test_every_command_agents_may_run_is_allowed(self):
        commands = commands_under("You may run")
        self.assertGreater(len(commands), 5)
        for command in commands:
            with self.subTest(command):
                self.assertIsNone(find_violation(command, PROJECT))

    def test_every_command_agents_must_never_run_is_refused(self):
        commands = commands_under("You must never run")
        self.assertGreater(len(commands), 15)
        for command in commands:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, PROJECT))


class DisguisedCommandTest(unittest.TestCase):
    def test_refuses_apply_however_it_is_written(self):
        for command in [
            "terraform apply -auto-approve",
            "terraform -chdir=environments/prod apply",
            "/opt/homebrew/bin/terraform apply",
            "tofu apply",
            "terragrunt apply",
            "TF_LOG=debug terraform apply",
            "env AWS_PROFILE=admin terraform apply",
            "sudo -E terraform apply",
            "timeout 60 terraform apply",
            "cd environments/prod && terraform apply",
            "terraform validate; terraform apply",
            "terraform validate\nterraform apply",
            "true | terraform apply",
            "terraform validate&terraform apply",
            "(terraform apply)",
            "{ terraform apply; }",
            "if true; then terraform apply; fi",
            "bash -c 'terraform apply'",
            "bash -lc 'cd environments/prod && terraform apply'",
            "eval 'terraform apply'",
            'echo "$(terraform apply)"',
            "echo `terraform apply`",
            "cat <(terraform apply)",
            'terra"form" apply',
            "terraform \\\n  apply",
            "echo prod | xargs -I{} terraform -chdir={} apply",
            "find environments -maxdepth 1 -exec terraform -chdir={} apply ;",
            "mise exec -- terraform apply",
            "docker run --rm hashicorp/terraform:1.17 apply",
            "time terraform apply",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, PROJECT))

    def test_refuses_the_other_tools_however_they_are_written(self):
        for command in [
            "bash -c 'aws s3 ls'",
            "bash -c 'az login'",
            "docker run mcr.microsoft.com/azure-cli az group list",
            "/usr/local/bin/aws s3 ls",
            "gh -R XYIAN/terraform-aws-guardrails workflow run apply.yml",
            "gh workflow enable apply.yml",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, PROJECT))

    def test_refuses_a_command_it_cannot_parse_when_it_names_a_guarded_tool(self):
        self.assertIsNotNone(find_violation("terraform apply 'unclosed", PROJECT))
        self.assertIsNotNone(find_violation("az group delete 'unclosed", PROJECT))
        self.assertIsNone(find_violation("echo 'unclosed", PROJECT))


class OrdinaryCommandTest(unittest.TestCase):
    def test_allows_work_that_only_mentions_terraform(self):
        for command in [
            "git commit -m 'docs: explain why agents never run terraform apply'",
            "grep -rn 'terraform apply' docs",
            "ls modules && cat README.md",
            "cd terraform-aws-guardrails",
            "ls aws azure",
            "git add aws azure",
            "grep -rn terraform apply.yml",
            "gh pr create --title 'feat: add a module' --body 'No aws call was made'",
            "gh run view 1234 --log-failed",
            "gh pr checks",
            "terraform -chdir=environments/dev validate",
            "terraform -chdir=modules/private-bucket init -backend=false -input=false",
            "terraform fmt -check -recursive -diff",
        ]:
            with self.subTest(command):
                self.assertIsNone(find_violation(command, PROJECT))


class UnmockedTestFileTest(unittest.TestCase):
    """`terraform test` creates real infrastructure when a test file does not mock the provider."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.project = Path(directory.name)
        self.write("stack/main.tf", 'resource "aws_s3_bucket" "this" {}\n')

    def write(self, path: str, content: str) -> None:
        file = self.project / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(content)

    def violation(self, test_file: str) -> str | None:
        self.write("stack/tests/example.tftest.hcl", test_file)
        return find_violation("terraform test", self.project)

    def test_allows_test_files_that_mock_the_provider(self):
        self.assertIsNone(self.violation('mock_provider "aws" {}\nrun "plan" {}\n'))

    def test_refuses_a_test_file_without_a_mock(self):
        self.assertIn("example.tftest.hcl", self.violation('run "plan" {}\n') or "")

    def test_refuses_a_mock_that_is_commented_out(self):
        self.assertIsNotNone(self.violation('# mock_provider "aws" {}\nrun "plan" {}\n'))

    def test_refuses_a_real_provider_next_to_the_mock(self):
        real = 'provider "aws" {\n  alias = "real"\n}\n'
        self.assertIsNotNone(self.violation(f'mock_provider "aws" {{}}\n{real}'))

    def test_refuses_a_mock_of_the_wrong_cloud(self):
        self.write("stack/main.tf", 'data "azurerm_client_config" "current" {}\n')
        self.assertIn("azurerm", self.violation('mock_provider "aws" {}\n') or "")
        self.assertIsNone(self.violation('mock_provider "azurerm" {}\n'))

    def test_follows_local_modules(self):
        self.write("stack/main.tf", 'module "inner" {\n  source = "../inner"\n}\n')
        self.write("inner/main.tf", 'resource "azurerm_storage_account" "this" {}\n')
        self.assertIsNotNone(self.violation('mock_provider "aws" {}\n'))
        self.assertIsNone(self.violation('mock_provider "azurerm" {}\n'))

    def test_refuses_a_module_that_it_cannot_read(self):
        self.write("stack/main.tf", 'module "remote" {\n  source = "example/remote/aws"\n}\n')
        self.assertIsNotNone(self.violation('mock_provider "aws" {}\n'))

    def test_refuses_options_that_run_tests_somewhere_else(self):
        for option in ["-cloud-run=app.terraform.io/o/m/aws", "-test-directory=/tmp/tests"]:
            with self.subTest(option):
                self.assertIsNotNone(find_violation(f"terraform test {option}", self.project))


class KnownGapTest(unittest.TestCase):
    """The threat model says these get through. If one is ever caught, correct the threat model."""

    def test_does_not_see_through_indirection(self):
        for command in [
            "T=terraform; $T apply",
            "./deploy.sh",
            "python3 -c 'import os; os.system(\"terraform \" + \"apply\")'",
        ]:
            with self.subTest(command):
                self.assertIsNone(find_violation(command, PROJECT))
