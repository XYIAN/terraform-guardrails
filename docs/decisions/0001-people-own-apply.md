# 1. People own apply

**Status:** accepted

## Context

AI agents write good Terraform, and testing it is safe. Applying it is different: a mistake can delete
data or open access, and an agent can be misled by text that it reads.

## Decision

Agents may do everything up to the pull request. Changes to a cloud happen only in the apply workflow,
after a person who did not start the run approves the plan. Agents get no cloud credentials, not even to
read.

## Consequences

- A change takes at least two people, also for `dev`.
- An agent cannot see what is really in the cloud, so a person must describe problems that only show there.
- The rules for agents can stay simple, because the boundary does not depend on them.

## Not chosen

- **Let agents apply to `dev`:** the habit and the credentials would then exist, and `prod` is one
  setting away.
- **Let agents plan with a role that can only read:** the state can contain secrets, and a plan runs
  code from providers. The mock plans answer most questions without that risk.
- **Rely on instructions alone:** an agent can misread or forget them.
