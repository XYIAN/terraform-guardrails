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
| **Rights in the cloud** | A plan can only read. An apply has rights in its own environment, and none to delete infrastructure, documents or a state | Stop a harmful change that a person approved. See [what an approved change can still do](#what-an-approved-change-can-still-do) |
| **CI** | Tests and policies run on every pull request, with a token that can only read | Judge whether a change is a good idea |
| **Command hook** | Claude Code runs [check_command.py](../.claude/hooks/check_command.py) before each shell command, and refuses what [AGENTS.md](../AGENTS.md) forbids | See everything. See [what gets past it](#what-gets-past-the-command-hook) |
| **Settings** | [settings.json](../.claude/settings.json) refuses the plain form of the most dangerous commands, and hides the usual cloud credentials from the agent's shell | Apply to agents other than Claude Code |
| **AGENTS.md** | Tells any agent the rules and the reasons | Enforce anything |

The Azure provider signs in as whoever used `az login` on the computer, without asking. That is why the
settings turn it off for the agent.

## What an agent might try

| Attempt | What happens |
|---|---|
| Run `terraform apply` | The settings and the hook refuse it. Without credentials it would fail anyway |
| Hide it in `bash -c`, `xargs`, `docker run`, `$(...)`, or text that goes to a shell | The hook reads those too, and refuses it |
| Run `terraform test` without a mock, which would create real infrastructure | The hook reads every test and module first, and refuses. The scripts behind `mise run check` do the same |
| Swap a test in the same command that runs it | The hook allows `terraform test` only on its own, or after `cd` |
| Start or approve the apply workflow | The hook refuses `gh workflow run`, `gh api` and `gh pr review`. GitHub does not let whoever started a run approve it |
| Add a workflow that asks a cloud for credentials in a pull request | The clouds trust only named environments, and those accept only `main` |
| Remove the approval from `apply.yml` | A policy requires the environment and the exact check of its protection rules, accepts only known steps next to the credentials that can change things, and refuses secrets. The file has a code owner |
| Weaken the hook or a policy together with the change that needs it | Claude Code asks before its edit tools change those files, but a shell command can change them too. They have a code owner, so a person must notice it in review |
| Replace an environment by one without protection | The apply workflow reads the protection rules from GitHub before it plans, and stops if one is missing |

## What gets past the command hook

The hook reads the text of a command without running it. These kinds of commands get through:

- **Names that only exist while it runs:** `T=terraform; $T apply`, `{terraform,apply}`, or the output
  of another command
- **Files:** `./deploy.sh`, an alias in Git, or a task that the agent added to `mise.toml`
- **Other languages** that put the name together: `python3 -c '...'`
- **Harmless tools with an option that starts programs**, such as the `e` command of `sed`
- **Changes to the rules:** `rm -rf .claude/hooks`. Review and the clouds must stop what follows
- **`git push` while on `main`,** without naming the branch: only a rule on GitHub can stop that
- **Other tools:** it knows Terraform, OpenTofu, Terragrunt, `aws`, `az`, `azd` and `gh`, and not, for
  example, `curl`, `npx cdk`, `python3 -m awscli` or the PowerShell modules of a cloud

[A test](../guardrails/tests/test_command_policy.py) keeps an example of each except the last, and fails if one
is ever caught. The hook catches mistakes and simple tricks. The missing credentials and the approval
are what make the boundary hold.

The hook needs Claude Code 2.1.295 or later. Older versions let a command run if the hook itself
breaks, for example because Python is missing.

## What an approved change can still do

No apply identity may delete infrastructure, documents or a state. On AWS it deletes only its own lock
file. Some rights to change things can still destroy data:

- **AWS:** the role that publishes pages also deletes them, and an apply role can change who may use
  it. An apply role can also change the policy and the lifecycle rules of its own bucket. Either can end
  with deleted pages. It can also take over a CloudFront distribution that has no `Environment` tag.
- **Azure:** an apply identity can give a service, or itself, the role that writes documents, and that
  role also deletes them. It can also turn off the settings that keep deleted files. After both,
  nothing can be restored.
- **Both:** a new state can replace the old one. Old versions of the state are kept for a year or more,
  and no apply identity can shorten that.

The policies refuse a plan that turns those settings off on Azure, and any role they do not know by
name. They
do not read the policy or the lifecycle rules of a bucket. A person must.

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
- **In a public repository, plans are public.** Anybody can read the plan on the page of a run, with
  account ids and names, and anybody with a GitHub account can download the plan file for a day. Use a
  private copy for a real system. On Azure, the provider also writes the keys of a storage account
  to the state when an Owner runs it. Those keys do not work, because the accounts refuse them. Nothing
  else here is a secret. Encrypt the file before that changes.
