# 4. Check policies on mock plans

**Status:** accepted

## Context

Policies need a plan, and `terraform plan` needs cloud credentials. Pull requests can contain code from
anybody, including an agent, so they must not get credentials.

## Decision

`terraform test -json -verbose` prints the plan of every test, also with mock providers.
[mock_plans.py](../../guardrails/mock_plans.py) saves those plans, and OPA checks them on every pull
request. The apply workflow checks the real plan again with the same policies.

IAM and bucket policies are written with `jsonencode` instead of the `aws_iam_policy_document` data
source, because a mock provider makes up the result of a data source.

## Consequences

- A policy can fail before anybody has a cloud account.
- Terraform does not document the plan inside the test output, so an update can break this. The check
  fails if it finds no plan, and the Terraform version is pinned.
- A mock plan always starts from nothing. It cannot show that a change would replace something.
- An [insecure example](../../policy/fixtures) for each cloud must be refused on every run, so a policy that
  stops working does not go unnoticed.
