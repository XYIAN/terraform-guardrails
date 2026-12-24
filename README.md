# Terraform on AWS and Azure, with guardrails for AI agents

![CI](https://github.com/XYIAN/terraform-guardrails/actions/workflows/ci.yml/badge.svg)

Two small, complete Terraform projects, one per cloud, set up so that people and AI agents can both
work on them. An agent can write a module, test it and open a pull request. Only a person can change
the cloud.

**Status:** this is an example. Every check in it runs without a cloud account, and none of it has
been applied to a real one. [What has not been tried](#what-has-not-been-tried) says what that leaves
open.

## What it shows

| | AWS | Azure |
|---|---|---|
| What it builds | A [private website](aws/modules/static-site): CloudFront in front of a closed S3 bucket | A [private document store](azure/modules/document-store): storage that only a private network can reach |
| Encryption key | KMS, for the state | Key Vault, for the documents and the state |
| Access without passwords | [IAM roles](aws/modules/github-oidc-role) for one GitHub environment | [Managed identities](azure/modules/github-identity) for one GitHub environment, and one for the application |
| Limit on rights that are given away | Permissions boundary | Condition on the role assignment |
| Lock on the state | A file in the bucket | A lease on the state file |

Both use the same rules, policies and workflow:

- **Tests without a cloud:** `terraform test` with mock providers, and policies checked against the
  plans that those tests make.
- **Rules for AI agents that are enforced:** [AGENTS.md](AGENTS.md) lists what an agent may run. A
  test reads that file and fails if the guard does something else.
- **A person approves every change:** GitHub Actions makes a plan, waits, and applies exactly that
  plan with credentials that expire.

## Run every check

Install [mise](https://mise.jdx.dev) and Python 3.9 or later. mise installs Terraform, TFLint, Trivy
and OPA in the versions that [mise.toml](mise.toml) names.

```bash
mise trust && mise install
mise run check
```

You need an internet connection, but no cloud account. One check at a time:

| Command | What it checks |
|---|---|
| `mise run format` | Layout of the Terraform files |
| `mise run test` | Every module and environment is valid and does what its tests say |
| `mise run policy` | The plans and the GitHub workflows follow the [policies](policy/rules) |
| `mise run guardrails` | The rules for AI agents block what they should, and let ordinary work through |
| `mise run lint` | TFLint, with the rules for both clouds |
| `mise run scan` | Trivy, for insecure settings. [Accepted findings](.trivyignore.yaml) have a reason |

## Find your way

| Path | What is there |
|---|---|
| [docs/architecture.md](docs/architecture.md) | What gets created, how a change reaches a cloud, and what is deliberately not here |
| [docs/threat-model.md](docs/threat-model.md) | What an AI agent with access to this repository could do, and what stops it |
| [docs/runbook.md](docs/runbook.md) | How a person sets this up, makes a change and undoes it |
| [docs/decisions](docs/decisions) | Why it is built this way |
| `aws`, `azure` | In each: `bootstrap` for the state and the identities, `modules`, and the environments `dev` and `prod` |
| [guardrails](guardrails) | The code behind the rules for agents |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to make a change |

## What has not been tried

- **Both clouds:** mock providers accept anything that fits the provider's schema. They cannot show
  that a cloud accepts a setting, or that the identities have every permission they need. Expect to
  correct the two `permissions.tf` files during the first real change.
- **The apply workflow:** a policy checks its structure, but it has never run. It stops until a
  person has set up the [environments and reviewers](docs/runbook.md#3-github-environments), and this
  repository does not have them.
- **The hook inside Claude Code:** tests start the hook as a separate process, with the input that the
  Claude Code documentation describes.
- **The checks on a Mac:** they run on Linux in CI. Only the Python tests have also run on macOS.

## Licence

[MIT](LICENSE)
