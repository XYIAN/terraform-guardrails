# 3. A module makes one decision safe

**Status:** accepted

## Context

A module that wraps one resource and passes on every setting adds a layer and no value. A module that
contains a whole system cannot be reused or tested in parts.

## Decision

A module exists when it takes a decision that callers should not have to repeat. `private-bucket`
and `private-storage` decide that files are encrypted, versioned and never public. `github-oidc-role`
and `github-identity` decide that trust means one environment of one repository. Those decisions are
not settings. Modules contain no provider
configuration and no names of environments.

There is no module that hides the difference between the clouds. Such a module can only offer what both
have, and the useful parts, such as private endpoints or permissions boundaries, are what differs.

## Consequences

- A caller cannot make files public by accident. That needs a different module, and a review.
- `private-storage` has one setting that opens it to the internet, for the state. Requests still need an
  identity with a role.
- Modules accept every version of a provider up to its next major one. Only the environments and `bootstrap` choose an
  exact one, in their lock files.
- Modules live in this repository and have no versions of their own. A change reaches `dev` and `prod`
  in one pull request, and `dev` is applied first.
