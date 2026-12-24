# 3. A module makes one decision safe

**Status:** accepted

## Context

A module that wraps one resource and passes on every setting adds a layer and no value. A module that
contains a whole system cannot be reused or tested in parts.

## Decision

A module exists when it takes a decision that callers should not have to repeat. `private-bucket`
decides that a bucket is private, encrypted and versioned. `github-oidc-role` decides that trust means
one environment of one repository. Those decisions are not settings. Modules contain no provider
configuration and no names of environments.

## Consequences

- A caller cannot make a public bucket by accident. A public bucket needs a different module, and a
  review.
- Modules accept any 6.x version of the AWS provider. Only the environments and `bootstrap` choose an
  exact one, in their lock files.
- Modules live in this repository and have no versions of their own. A change reaches `dev` and `prod`
  in one pull request, and `dev` is applied first.
