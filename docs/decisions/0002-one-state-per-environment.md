# 2. One state per environment

**Status:** accepted

## Context

Everything in one state shares one lock, one set of permissions and one worst case.

## Decision

In each cloud, `bootstrap`, `dev` and `prod` are separate directories with separate states. Each
identity can only open the state of its own environment. The settings of the backend come from a file
that is not committed.

| | AWS | Azure |
|---|---|---|
| Separation | A folder per environment in one bucket. The role names the exact file | A container per environment in one account, because Azure gives roles per container |
| Lock | A file next to the state. Terraform has deprecated locking with DynamoDB | A lease on the state file, which the backend always takes |
| Sign-in | A role | An identity in Entra ID. The keys of the account are turned off |
| First use | Terraform starts without a state | Terraform writes an empty state, so a person must open each one once |

## Consequences

- A plan for `dev` cannot contain a change to `prod`, and the rights of the `dev` identity stop at its
  own environment.
- `dev` and `prod` repeat some code. The differences are visible in a plain `diff`, and the modules keep
  the repetition small.
- `bootstrap` has no workflow. It changes rarely, and it holds the rights of everything else, so an
  administrator applies it by hand.

## Not chosen

- **Terraform workspaces:** all environments share the code and the backend settings, so the difference
  between `dev` and `prod` is a word that somebody typed earlier.
- **A bucket or storage account per environment:** stronger, and the right step together with a cloud
  account or subscription per environment.
