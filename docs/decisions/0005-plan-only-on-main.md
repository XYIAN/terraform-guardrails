# 5. Real plans run only on `main`

**Status:** accepted

## Context

Many teams run `terraform plan` on every pull request and post the result as a comment. A plan runs the
code of the pull request, including its providers and data sources, with credentials that can read the
state.

## Decision

A pull request gets a mock plan. The real plan is made after the merge, from `main`, and a person
approves that exact plan before it is applied.

## Consequences

- Code that nobody reviewed never gets cloud credentials.
- A reviewer sees the real plan after the merge, not before. If it is wrong, they reject it and correct
  the code. `main` can then briefly describe something that was not applied.
