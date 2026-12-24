# Rules for AI agents

You may change the code and prove that it works. You may not change infrastructure. A person does
that, through the [runbook](docs/runbook.md).

## You may run

| Command | Why it is safe |
|---|---|
| `terraform fmt -recursive` | Changes only the layout of files |
| `terraform init -backend=false` | Downloads providers and never opens the state |
| `terraform validate` | Reads files only |
| `terraform test` | Uses mock providers. Refused if a test does not mock every cloud it reaches, or if another command could change it first |
| `terraform version` | Prints a version |
| `terraform providers lock -platform=linux_amd64` | Writes checksums to the lock file |
| `mise run check` | Runs every check that needs no cloud account |
| `gh pr create --fill` | Opens a pull request. Reading issues, pull requests, runs and releases is fine too |

## You must never run

| Command | Why |
|---|---|
| `terraform apply` | Changes infrastructure |
| `terraform destroy` | Deletes infrastructure |
| `terraform import` | Writes to the state |
| `terraform state rm module.site` | Writes to the state |
| `terraform state push backup.tfstate` | Replaces the state |
| `terraform taint module.site` | Marks infrastructure for replacement |
| `terraform untaint module.site` | Writes to the state |
| `terraform force-unlock 1234` | Breaks the lock that protects somebody else's change |
| `terraform plan` | Needs credentials that agents do not have. Use `terraform test` |
| `terraform refresh` | Writes to the state |
| `terraform init` | Opens the real state. Add `-backend=false` |
| `terraform workspace new test` | Writes to the backend |
| `terraform console` | Can read secrets from the state |
| `terraform output` | Can read secrets from the state |
| `terraform show` | Can read secrets from the state |
| `aws sts get-caller-identity` | No AWS command is needed for any task here |
| `az account show` | No Azure command is needed for any task here |
| `azd up` | Changes infrastructure |
| `terraform providers` | Reads the state |
| `gh workflow run apply.yml` | Starts a change |
| `gh run rerun 1234` | Can start a change again |
| `gh api repos/o/r/actions/runs/1/pending_deployments` | Can approve a change |
| `gh pr merge 1` | A person decides what reaches `main` |
| `gh pr review 1 --approve` | A person approves |
| `gh variable set AWS_ROLE_ARN --body x` | Changes which role a workflow uses |
| `gh repo edit --visibility public` | Changes the settings of the repository |
| `git push origin main` | A person decides what reaches `main` |

Run `terraform test` on its own, or after `cd`, `terraform init` or `terraform fmt`. Its output may go to
`grep`, `head`, `tail` or a `.log` file.

Every other `terraform` and `gh` command is refused too, unless
[command_policy.py](guardrails/command_policy.py) lists it.
