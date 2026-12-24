# 2. One state per environment

**Status:** accepted

## Context

Everything in one state shares one lock, one set of permissions and one worst case.

## Decision

`bootstrap`, `dev` and `prod` are separate directories with separate states, in one bucket. Each role
can only open the state of its own environment. The settings of the backend come from a file that is
not committed. Locking uses a file in the same bucket, because Terraform has deprecated locking with
DynamoDB.

## Consequences

- A mistake in `dev` cannot change `prod`.
- `dev` and `prod` repeat some code. The differences are visible in a plain `diff`, and the modules keep
  the repetition small.
- `bootstrap` has no workflow. It changes rarely, and it holds the rights of everything else, so an
  administrator applies it by hand.

## Not chosen

- **Terraform workspaces:** all environments share the code and the backend settings, so the difference
  between `dev` and `prod` is a word that somebody typed earlier.
- **A bucket per environment:** stronger, and the right step together with an AWS account per
  environment.
