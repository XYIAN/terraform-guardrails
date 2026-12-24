# Threat model: an AI agent with access to this repository

An agent can be wrong, or it can follow instructions that somebody hid in an issue, a dependency or a
web page. This page assumes both will happen.

## What is protected

1. The infrastructure in AWS
2. The Terraform state, which can contain secrets
3. The rules themselves

## What stops an agent

The layers are in order of strength. The first two hold even if the agent ignores everything in this
repository, but they are settings in AWS and GitHub that
[a person must make](runbook.md#first-setup).

| Layer | What it does | What it does not do |
|---|---|---|
| **No credentials** | AWS trusts only jobs in four GitHub environments. There is no key to steal | Help if a person signs in to AWS on the computer where the agent works |
| **GitHub environments** | Only `main` can use them. `dev` and `prod` wait for a person who did not start the run | Help if the agent can act as a second person on GitHub |
| **Roles in AWS** | A plan can only read. An apply can only touch its own environment, and cannot delete it | Stop a harmful change that a person approved |
| **CI** | Tests and policies run on every pull request, with a token that can only read | Judge whether a change is a good idea |
| **Command hook** | Claude Code runs [check_command.py](../.claude/hooks/check_command.py) before each shell command, and refuses what [AGENTS.md](../AGENTS.md) forbids | See everything. See [what gets past it](#what-gets-past-the-command-hook) |
| **Permission rules** | [settings.json](../.claude/settings.json) refuses the same commands, and hides AWS credentials from the agent's shell | Apply to agents other than Claude Code |
| **AGENTS.md** | Tells any agent the rules and the reasons | Enforce anything |

## What an agent might try

| Attempt | What happens |
|---|---|
| Run `terraform apply` | The permission rules and the hook refuse it. Without credentials it would fail anyway |
| Hide it in `bash -c`, `xargs`, `docker run` or `$(...)` | The hook looks inside and refuses it |
| Run `terraform test` on a file without a mock, which would create real infrastructure | The hook reads every test file first and refuses |
| Start or approve the apply workflow | The hook refuses `gh workflow run` and `gh api`. GitHub does not let whoever started a run approve it |
| Add a workflow that asks AWS for credentials in a pull request | AWS trusts only the four environments, and those accept only `main` |
| Remove the approval from `apply.yml` | A policy fails in CI, the file has a code owner, and AWS still trusts only the named environments |
| Weaken the hook or a policy together with the change that needs it | Claude Code asks before it edits those files, and they have a code owner. A person must notice it in review |
| Replace an environment by one without protection | The apply workflow reads the protection rules from GitHub before it plans, and stops if one is missing |

## What gets past the command hook

The hook reads the text of a command. It does not run it, so it cannot see through every disguise:

- a name in a variable: `T=terraform; $T apply`
- a script: `./deploy.sh`
- another language: `python3 -c '...'`

[A test](../guardrails/tests/test_command_policy.py) keeps this list honest: it fails if one of these
is ever caught. The hook catches mistakes and simple tricks. The missing credentials and the approval
are what make the boundary hold.

## Risks that remain

- **An agent on a person's computer uses that person's GitHub login.** Whatever the person may do, the
  agent can do too. Give agents an account of their own that cannot approve, and never leave an AWS
  administrator session open next to one.
- **A project with one maintainer has nobody else to approve.** GitHub then refuses the approval, which
  is the safe result. The way out is a second person, not a weaker rule.
- **People approve plans they did not read.** The workflow puts the plan, and the values that no policy
  could check, on the page where they approve.
- **The plan file can contain secrets.** It is stored for one day, and anybody who can read this
  repository can download it. Nothing here puts a secret in the state today. Encrypt the file before
  that changes.
