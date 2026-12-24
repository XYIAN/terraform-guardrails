from __future__ import annotations

import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from guardrails.command_policy import find_violation

PROJECT = Path(__file__).resolve().parents[2]
SCRIPTS_WITH_TESTS = [PROJECT / "scripts/test-terraform.sh", PROJECT / "scripts/check-policies.sh"]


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
    def test_refuses_init_when_anything_turns_the_backend_on(self):
        for command in [
            "terraform init -backend=false -backend=true",
            "terraform init --backend=true",
            "TF_CLI_ARGS_init=-backend=true terraform init -backend=false",
            "export TF_CLI_ARGS=-backend=true",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, PROJECT))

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
            "terraform -chdir=$(git rev-parse --show-toplevel)/aws/environments/dev apply",
            "terraform -chdir=`pwd`/aws/environments/dev apply",
            "terraform >log apply",
            "terraform 2>&1 apply",
            "terraform apply # it's approved",
            "echo 'terraform apply' | sh",
            "echo terraform apply | bash",
            "bash <<< 'terraform apply'",
            "bash <<EOF\nterraform apply\nEOF",
            "cat <<EOF\n$(terraform apply)\nEOF",
            "echo $(grep ')' notes.md; terraform apply)",
            "mise x -c 'terraform apply'",
            "bash -c -e 'terraform apply'",
            "env -S 'terraform apply'",
            "fish -c 'terraform apply'",
            "docker run hashicorp/terraform@sha256:0123 apply",
            "while true; do terraform apply; done",
            "! terraform apply",
            "TERRAFORM apply",
            "echo $'terraform apply' | sh",
            "terraform apply -- -help",
            "a#b; terraform apply",
            "python3 -c 'import os; os.system(\"terraform apply\")'",
            "echo apply | xargs terraform",
            "echo 'terraform apply' | sudo bash",
            "echo 'terraform apply' | env bash",
            "timeout 60 bash <<EOF\nterraform apply\nEOF",
            "source <(echo terraform apply)",
            'bash -c "$(echo terraform apply)"',
            "mise -C aws exec -- terraform apply",
            "mise -y x -- terraform apply",
            "git rebase -x 'terraform apply' HEAD~1",
            "git submodule foreach terraform apply",
            "git -C aws bisect run terraform apply",
            "echo $'a\\'b'; terraform apply #'",
            "$'\\x74erraform' apply",
            "make -f x terraform apply",
            "aws-vault exec admin -- terraform init",
            "function go { terraform apply; }; go",
            "coproc terraform apply",
            'cat "2"<<EOF\n$(terraform apply)\nEOF',
            "git rebase --exec='terraform apply' HEAD~1",
            "echo -backend=true | xargs terraform init -backend=false",
            "echo terraform apply | bash -s x",
            "echo terraform apply | bash /dev/stdin",
            "echo $'\\x9'; terra\"\"form apply",
            "# note \\\nterraform apply",
            "cat <<'EOF'\nfoo \\\nEOF\nterraform apply",
            'cat <<"EOF"\nfoo \\\nEOF\nterraform apply',
            "cat <<\\EOF\nfoo \\\nEOF\nterraform apply",
            "((x = 1 << 2))\nterraform apply",
            "((true); terraform apply)",
            "((terraform apply); true)",
            ". <(echo terraform apply)",
            "echo `echo \\`terraform apply\\``",
            "cat <<EOF\nsay \"hello\" $(terraform apply)\nEOF",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, PROJECT))

    def test_refuses_to_bring_back_the_settings_of_a_cloud(self):
        for command in [
            "AWS_CONFIG_FILE=~/.aws/config terraform validate",
            "ARM_USE_CLI=true AZURE_CONFIG_DIR=~/.azure mise run check",
            "export AWS_PROFILE=admin",
            "env ARM_USE_CLI=true mise run check",
            "TF_CLI_ARGS_init+=-backend=true terraform init -backend=false",
            "read TF_CLI_ARGS_init <<< -backend=true; export TF_CLI_ARGS_init",
            "unset ARM_USE_CLI AZURE_CONFIG_DIR",
            "env -u AWS_CONFIG_FILE mise run check",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, PROJECT))

    def test_refuses_the_other_tools_however_they_are_written(self):
        for command in [
            "bash -c 'aws s3 ls'",
            "bash -c 'az login'",
            "docker run mcr.microsoft.com/azure-cli az group list",
            "/usr/local/bin/aws s3 ls",
            "gh -R XYIAN/terraform-guardrails workflow run apply.yml",
            "gh workflow enable apply.yml",
            "gh workflow run apply.yml -f environment=dev # don't wait",
            "gh secret set KEY",
            "gh alias set go 'workflow run'",
            "git push origin HEAD:main",
            "git push --force origin +main",
            "git push origin HEAD:refs/heads/main",
            "git push --all origin",
            "git push --mirror origin",
            "git push origin 'refs/heads/*'",
            "git -C . push origin main",
            "gh auth token",
            "gh auth status --show-token",
            "sudo aws s3 ls",
            "command aws s3 ls",
            "REGION=x aws s3 ls",
            "X+=1 aws s3 ls",
            "aws-vault exec admin -- aws s3 ls",
            "op run -- aws s3 ls",
            "arch -arm64 gh workflow run apply.yml",
            "unbuffer gh pr merge 1",
            "function f { aws s3 ls; }; f",
            "find . -name x -exec aws s3 ls ;",
            "git push origin heads/main",
            "X+=1 git push origin main",
            "git push origin HEAD:heads/main",
            "git push --branches origin",
            "git push origin :",
            "git --git-dir .git push origin main",
            "git --work-tree . push origin main",
            "gh auth status --show-token=true",
            "gh auth status -at",
            "gh pr -t view merge 1 --squash",
            "gh workflow -r view run apply.yml",
            "gh pr merge 1 --body --help",
            "if true; then aws s3 ls; fi",
            "xargs -n1 az group delete",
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
            "cd terraform-guardrails",
            "ls aws azure",
            "git add aws azure",
            "grep -rn terraform apply.yml",
            "gh pr create --title 'feat: add a module' --body 'No aws call was made'",
            "gh run view 1234 --log-failed",
            "gh pr checks",
            "terraform -chdir=environments/dev validate",
            "terraform -chdir=modules/private-bucket init -backend=false -input=false",
            "terraform fmt -check -recursive -diff",
            "terraform --chdir=aws/bootstrap validate",
            "terraform apply -help",
            "terraform validate # don't touch the state",
            "git commit -m 'docs: explain `terraform apply`'",
            "grep -rn aws modules",
            "grep terraform README.md",
            "find . -name terraform -type d",
            "mise install terraform tflint",
            "cat > notes.md <<'EOF'\nterraform apply\nEOF",
            "echo 'never run terraform apply'",
            "git push -u origin feature",
            "cd aws/bootstrap && terraform test",
            "terraform validate; echo $(grep ')' notes.md)",
            "LC_ALL=C grep -rn terraform apply.yml",
            "if grep terraform apply.yml; then ls; fi",
            "gh -R XYIAN/terraform-guardrails pr view 1",
            "gh workflow run --help",
            "terraform \\\n  validate",
            "terraform 2>log validate",
            "git commit -m \"$(cat <<'EOF'\ndon't break\nor run `terraform apply`\nEOF\n)\"",
            "gh pr edit --body \"$(cat <<'EOF'\n1) It's `aws s3 ls`\nEOF\n)\"",
            "tree aws azure",
            "du -sh aws azure",
            "[ -d aws ] && echo yes",
            "for cloud in aws azure; do ls $cloud; done",
            "tar czf copy.tgz aws azure",
            "which terraform tflint",
            "command -v aws az terraform",
            "brew install terraform tflint",
            "git push origin feature/main",
            "git log --grep push main",
            "grep -rn AWS_REGION= .github",
            "grep -rn TF_CLI_ARGS guardrails",
            "gh auth status",
            "gh label list",
            "gh release list",
            "gh search issues terraform",
            "ls | xargs terraform fmt",
            "find aws azure -name '*.tf' -exec wc -l {} +",
            "echo $'\\x9'; terraform validate",
            "gh auth status --hostname github.com",
            "[ -d aws -a -d azure ]",
            "git commit -m 'explain terraform apply' && bash scripts/lint-terraform.sh",
            "gh --version",
            "gh help",
            "echo $((1 << 2))\nls",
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
        for option in [
            "--cloud-run=app.terraform.io/o/m/aws",
            "--test-directory=/tmp/tests",
            "-cloud-run=app.terraform.io/o/m/aws",
            "-test-directory=/tmp/tests",
        ]:
            with self.subTest(option):
                self.assertIsNotNone(find_violation(f"terraform test {option}", self.project))

    def test_refuses_to_test_another_project(self):
        self.violation('mock_provider "aws" {}\n')
        for command in [
            "cd /tmp && terraform test",
            "cd .. && terraform test",
            'cd "$HOME" && terraform test',
            "terraform -chdir=/tmp test",
            "terraform -chdir=$(mktemp -d) test",
            "(cd stack); cd ../other && terraform test",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, self.project))
        self.assertIsNotNone(find_violation("terraform test", self.project, Path("/tmp")))
        self.assertIsNone(find_violation("cd stack && terraform test", self.project))

    def test_refuses_a_mock_that_does_not_replace_the_default_provider(self):
        for test_file in [
            'mock_provider "aws" {\n  alias = "other"\n}\n',
            '/*\nmock_provider "aws" {}\n*/\n',
            'mock_provider "aws" {}\nprovider aws {}\n',
        ]:
            with self.subTest(test_file):
                self.assertIsNotNone(self.violation(test_file))

    def test_follows_modules_that_only_a_test_uses(self):
        self.write("setup/main.tf", 'resource "azurerm_storage_account" "this" {}\n')
        run = 'run "setup" {\n  module {\n    source = "../setup"\n  }\n}\n'
        self.assertIsNotNone(self.violation(f'mock_provider "aws" {{}}\n{run}'))

    def test_refuses_a_test_that_writes_a_real_state(self):
        run = 'run "x" {\n  backend "s3" {}\n}\n'
        self.assertIsNotNone(self.violation(f'mock_provider "aws" {{}}\n{run}'))

    def test_refuses_json_that_it_does_not_read(self):
        self.violation('mock_provider "aws" {}\n')
        self.write("stack/more.tf.json", "{}")
        self.assertIsNotNone(find_violation("terraform test", self.project))

    def test_refuses_a_test_file_in_json(self):
        self.write("stack/main.tf", "")
        self.write("stack/tests/example.tftest.json", "{}")
        self.assertIsNotNone(find_violation("terraform test", self.project))

    def test_checks_the_test_files_of_opentofu_too(self):
        self.write("stack/tests/example.tofutest.hcl", 'run "plan" {}\n')
        self.assertIsNotNone(find_violation("tofu test", self.project))

    def test_tells_providers_with_similar_names_apart(self):
        code = 'provider "google-beta" {}\nresource "google_project" "this" {}\n'
        self.write("stack/main.tf", code)
        google, beta = 'mock_provider "google" {}\n', 'mock_provider "google-beta" {}\n'
        self.assertIsNotNone(self.violation(google))
        self.assertIsNone(self.violation(google + beta))

    def test_refuses_a_test_next_to_a_command_that_could_change_it(self):
        self.violation('mock_provider "aws" {}\n')
        for command in [
            "cp /tmp/other.hcl stack/tests/a.tftest.hcl && terraform test",
            "terraform fmt - < /tmp/other.hcl > stack/tests/a.tftest.hcl; terraform test",
            "terraform test | tail /tmp/other.hcl > stack/tests/a.tftest.hcl; terraform test",
            "terraform test -filter=$(cp /tmp/other.hcl stack/tests/a.tftest.hcl)",
            "cd -P /tmp; terraform test",
            "cd -- /tmp; terraform test",
            "cd -; terraform test",
            "cd; terraform test",
            "terraform test | tail /tmp/other.hcl > stack/tests/a.tftest.hcl",
            "terraform test | tail /tmp/other.hcl >> stack/main.tf",
            "terraform test | tee stack/main.tf",
            "cd new && terraform init -backend=false -from-module=/tmp/x && terraform test",
            "cd stack/.terraform/x && terraform test",
            "command cd /tmp; terraform test",
            "CDPATH=/tmp cd stack; terraform test",
            "env -C /tmp terraform test",
            "bash -c 'cd /tmp; terraform test'",
        ]:
            with self.subTest(command):
                self.assertIsNotNone(find_violation(command, self.project))

    def test_allows_the_usual_ways_to_run_one_test(self):
        self.violation('mock_provider "aws" {}\n')
        for command in [
            "cd stack && terraform init -backend=false && terraform test 2>&1 | tail -20",
            "terraform -chdir=stack test | grep -v pass",
            "terraform -chdir=stack test -verbose",
            "terraform fmt -recursive && terraform -chdir=stack test",
            "terraform -chdir=stack test; echo $?",
            "terraform -chdir=stack test -json | jq .",
            "terraform -chdir=stack test > test.log 2>&1",
            "terraform -chdir=stack test 2>/dev/null",
            "time terraform -chdir=stack test",
            "terraform -chdir=stack test | tee test.log",
            "TF_LOG=debug terraform -chdir=stack test",
        ]:
            with self.subTest(command):
                self.assertIsNone(find_violation(command, self.project))

    def test_refuses_a_provider_that_the_mock_does_not_reach(self):
        for code in [
            'provider "aws" {\n  alias = "use1"\n}\n',
            'resource "aws_s3_bucket" "x" {\n  provider = real\n}\n',
            'module "x" {\n  source = "../x"\n  providers = { aws = aws.real }\n}\n',
            'resource "terraform_data" "x" {\n  provisioner "local-exec" {}\n}\n',
            'action "azurerm_x" "x" {}\n',
            'ephemeral "azurerm_x" "x" {}\n',
            'data "terraform_remote_state" "x" {}\n',
            'resource "terraform_data" "x" {\n  provisioner"local-exec" {}\n}\n',
            'resource "aws_s3_bucket" "x" { provider = real }\n',
            'provider"azurerm" {}\n',
        ]:
            with self.subTest(code):
                self.write("x/main.tf", "")
                self.write("stack/main.tf", code)
                self.assertIsNotNone(self.violation('mock_provider "aws" {}\n'))

    def test_is_not_confused_by_text(self):
        mock, real = 'mock_provider "aws" {}\n', 'provider "aws" {}\n'
        for test_file in [
            f'{mock}locals {{\n  a = "/*"\n}}\n{real}locals {{\n  b = "*/"\n}}\n',
            f"locals {{\n  a = <<EOF\n{mock}EOF\n}}\n",
            f'{mock}locals {{\n  a = "${{f("}}")}} /*"\n}}\n{real}# */\n',
            'mock_provider "aws" {\n  x = "}"\n  alias = "other"\n}\n',
            f'{mock}locals {{\n  a = "not closed\n',
            f"{mock}locals {{\n  a = <<EOF\n",
            f'{mock}variables {{\n  a = "$${{" # "\n  # {{\n}}\n{real}# }}"\n',
            f"{mock}/* not closed\n",
            f'{mock}provider"aws" {{}}\n',
        ]:
            with self.subTest(test_file):
                self.assertIsNotNone(self.violation(test_file))
        self.write("stack/main.tf", 'resource "terraform_data" "x" {}\n')
        texts = '  a = "https://x # { $${ %%{"\n  b = "%{if true}"}"%{endif}"\n'
        self.assertIsNone(self.violation(f"variables {{\n{texts}}}\n"))

    def test_script_checks_the_mocks_before_it_runs_the_tests(self):
        check = [sys.executable, "-B", "-m", "guardrails.terraform_tests"]
        for script in SCRIPTS_WITH_TESTS:
            before = script.read_text().split("terraform ")[0]
            self.assertIn("python3 -B -m guardrails.terraform_tests\n", before)
        self.write("stack/tests/example.tftest.hcl", 'run "plan" {}\n')
        (self.project / "guardrails").symlink_to(PROJECT / "guardrails")
        refused = subprocess.run(check, cwd=self.project, capture_output=True, text=True)
        self.assertEqual(refused.returncode, 1)
        self.assertIn("example.tftest.hcl", refused.stderr)

    def test_ignores_what_terraform_downloaded(self):
        self.violation('mock_provider "aws" {}\n')
        self.write("stack/.terraform/modules/x/tests/x.tftest.hcl", 'provider "aws" {}\n')
        self.assertIsNone(find_violation("terraform test", self.project))


class KnownGapTest(unittest.TestCase):
    """The threat model says these get through. If one is ever caught, correct the threat model."""

    def test_does_not_see_through_indirection(self):
        for command in [
            "T=terraform; $T apply",
            "{terraform,apply}",
            "./deploy.sh",
            "python3 -c 'import os; os.system(\"terra\" + \"form apply\")'",
            "git -c alias.go='!terraform apply' go",
            "git push",
            "$(echo terraform) apply",
            "sed -n '1e terraform apply' README.md",
            "rm -rf .claude/hooks",
        ]:
            with self.subTest(command):
                self.assertIsNone(find_violation(command, PROJECT))
