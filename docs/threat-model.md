# Threat model: an AI agent with access to this repository

An agent can be wrong, or it can follow instructions that somebody hid in an issue, a dependency or a
web page. This page assumes both will happen.

## What is protected

1. The infrastructure in AWS and Azure
2. The Terraform state, which can contain secrets
3. The rules themselves

## What stops an agent

The layers are in order of strength. The first three hold even if the agent ignores everything in this
repository, but they are settings in the clouds and in GitHub that
[a person must make](runbook.md#first-setup).

| Layer | What it does | What it does not do |
|---|---|---|
| **No credentials** | The apply and plan identities trust only named GitHub environments of this repository. No key is stored anywhere | Help if a person signs in to a cloud on the computer where the agent works |
| **GitHub environments** | Only `main` can use them. `aws-dev`, `aws-prod`, `azure-dev` and `azure-prod` wait for a person who did not start the run | Help if the agent can act as a second person on GitHub |
| **Rights in the cloud** | A plan can only read. An apply has rights in its own environment, and none to delete infrastructure | Stop a harmful change that a person approved. See [what an approved change can still do](#what-an-approved-change-can-still-do) |
| **CI** | Tests and policies run on every pull request, with a token that can only read | Judge whether a change is a good idea |
| **Command hook** | Claude Code runs [check_command.py](../.claude/hooks/check_command.py) before each shell command, and refuses what [AGENTS.md](../AGENTS.md) forbids | See everything. See [what gets past it](#what-gets-past-the-command-hook) |
| **Settings** | [settings.json](../.claude/settings.json) refuses the plain form of the most dangerous commands, and hides cloud credentials from the agent's shell | Apply to agents other than Claude Code |
| **AGENTS.md** | Tells any agent the rules and the reasons | Enforce anything |

The Azure provider signs in as whoever used `az login` on the computer, without asking. That is why the
settings turn it off for the agent.

## What an agent might try

| Attempt | What happens |
|---|---|
| Run `terraform apply` | The settings and the hook refuse it. Without credentials it would fail anyway |
| Hide it in `bash -c`, `xargs`, `docker run`, `$(...)`, or text that goes to a shell | The hook reads those too, and refuses it |
| Run `terraform test` without a mock, which would create real infrastructure | The hook reads every test and module first, and refuses |
| Start or approve the apply workflow | The hook refuses `gh workflow run`, `gh api` and `gh pr review`. GitHub does not let whoever started a run approve it |
| Add a workflow that asks a cloud for credentials in a pull request | The clouds trust only named environments, and those accept only `main` |
| Remove the approval from `apply.yml` | A policy requires the environment and the check of its protection rules, and the file has a code owner |
| Weaken the hook or a policy together with the change that needs it | Claude Code asks before it edits those files, and they have a code owner. A person must notice it in review |
| Replace an environment by one without protection | The apply workflow reads the protection rules from GitHub before it plans, and stops if one is missing |

## What gets past the command hook

The hook reads the text of a command without running it. These kinds of commands get through:

- **Names that only exist while it runs:** `T=terraform; $T apply`, or the output of another command
- **Files:** `./deploy.sh`, an alias in Git, or a task that the agent added to `mise.toml`
- **Other languages** that put the name together: `python3 -c '...'`
- **`git push` while on `main`:** only a rule on GitHub can stop that
- **Other tools:** it knows Terraform, OpenTofu, Terragrunt, `aws`, `az`, `azd` and `gh`, and not, for
  example, `curl` or the PowerShell modules of a cloud

[A test](../guardrails/tests/test_command_policy.py) keeps examples of the first three, and fails if one
is ever caught. The hook catches mistakes and simple tricks. The missing credentials and the approval
are what make the boundary hold.

The hook needs Claude Code 2.1.295 or later. Older versions let a command run if the hook itself
breaks, for example because Python is missing.

## What an approved change can still do

No identity has a right to delete infrastructure, but some rights to change things can destroy data:

- **AWS:** an apply role can change the policy and the lifecycle rules of its own bucket. Either can end
  with deleted pages.
- **Azure:** an apply identity can give any service in its resource group the right to write documents,
  and with that to delete them. It can also delete its own state. Both can be restored: documents for 7
  days in `dev` and 90 in `prod`, the state for a year.

This is why a person reads the plan, and why old versions are kept.

## Risks that remain

- **An agent on a person's computer uses that person's GitHub login.** Whatever the person may do, the
  agent can do too. Give agents an account of their own that cannot approve, and never leave a cloud
  administrator session open next to one.
- **A project with one maintainer has nobody else to approve.** GitHub then refuses the approval, which
  is the safe result. The way out is a second person, not a weaker rule.
- **The site repository has its own rules.** Its `dev` and `prod` environments can publish pages. They
  need the same branch rule, in that repository.
- **People approve plans they did not read.** The workflow puts the plan on the page where they approve,
  with the names of the values that no policy could check because nobody knows them yet.
- **The plan file can contain secrets.** It is stored for one day, and anybody who can read this
  repository can download it. Nothing here puts a secret in the state today. Encrypt the file before
  that changes.
