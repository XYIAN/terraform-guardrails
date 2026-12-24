# 6. One repository for both clouds

**Status:** accepted

## Context

AWS and Azure share no resources here, so they could live in two repositories. What they do share is
everything that decides who may change them: the rules for agents, the hook, the policies for
workflows, the apply workflow and the runbook.

## Decision

One repository, with `aws` and `azure` next to each other and one copy of everything shared. Each
cloud has its own modules, state, identities and GitHub environments. The two directories have the same
layout on purpose, so a reader can compare them.

## Consequences

- A rule is written and tested once, and applies to both clouds.
- Nothing connects the clouds at run time. A run changes one environment of one cloud, and its
  identity has no rights in the other.
- Every pull request runs the checks for both clouds, which takes about a minute longer.
- Everybody who can review one cloud can review the other. Teams that must not should split the
  repository, and move the shared rules to a third one with versions.
