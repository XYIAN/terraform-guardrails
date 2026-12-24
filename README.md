# Terraform on AWS, with guardrails for AI agents

A small, complete Terraform project for a private website on AWS, set up so that people and AI
agents can both work on it. An agent can write a module, test it and open a pull request. Only a
person can change AWS.

**Status:** this is an example. Every check in it runs without an AWS account, and none of it has
been applied to a real one. [What has not been tried](#what-has-not-been-tried) says what that
leaves open.

## What it shows

- **Infrastructure:** three small [modules](modules) combined into a `dev` and a `prod`
  [environment](environments), and a [bootstrap](bootstrap) for the state bucket and the roles.
- **Tests without AWS:** `terraform test` with mock providers, and policies checked against the
  plans that those tests make.
- **Rules for AI agents that are enforced:** [AGENTS.md](AGENTS.md) lists what an agent may run. A
  test reads that file and fails if the guard does something else.
- **A person approves every change:** GitHub Actions makes a plan, waits, and applies exactly that
  plan with credentials that expire within an hour.

## Run every check

Install [mise](https://mise.jdx.dev) and Python 3.10 or later. mise installs Terraform, TFLint,
Trivy and OPA in the versions that [mise.toml](mise.toml) names.

```bash
mise trust && mise install
mise run check
```

You need an internet connection, but no AWS account. One check at a time:

| Command | What it checks |
|---|---|
| `mise run format` | Layout of the Terraform files |
| `mise run test` | Every module and environment is valid and does what its tests say |
| `mise run policy` | The plans and the GitHub workflows follow the [policies](policy/rules) |
| `mise run guardrails` | The rules for AI agents block what they should, and nothing else |
| `mise run lint` | TFLint, with the rules for AWS |
| `mise run scan` | Trivy, for insecure settings. [Accepted findings](.trivyignore.yaml) have a reason |

## Find your way

| Path | What is there |
|---|---|
| [docs/architecture.md](docs/architecture.md) | What gets created, how a change reaches AWS, and what is deliberately not here |
| [docs/threat-model.md](docs/threat-model.md) | What an AI agent with access to this repository could do, and what stops it |
| [docs/runbook.md](docs/runbook.md) | How a person sets this up, makes a change and undoes it |
| [docs/decisions](docs/decisions) | Why it is built this way |
| [guardrails](guardrails) | The code behind the rules for agents |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to make a change |

## What has not been tried

- **AWS:** mock providers accept anything that fits the provider's schema. They cannot show that AWS
  accepts a setting, or that the roles have every permission they need. Expect to correct the
  permission lists in `bootstrap/permissions.tf` during the first real change.
- **The apply workflow:** a policy checks its structure, but it has never run. GitHub offers required
  reviewers for private repositories only on its Enterprise plan, so it needs a public repository or
  that plan.
- **The hook inside Claude Code:** tests start the hook as a separate process, with the input that the
  Claude Code documentation describes.

## Licence

[MIT](LICENSE)
