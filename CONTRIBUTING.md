# Contributing

1. Create a branch.
2. Write the test first, and see it fail for the reason you expect.
3. Make the change, then run `mise run check`.
4. Open a pull request. CI runs the same checks and lists what the mock plans would create.

AI agents follow [AGENTS.md](AGENTS.md) as well.

## Where a test belongs

| You change | Test it in |
|---|---|
| A module | `modules/<name>/tests` |
| What an environment contains | `environments/<name>/tests` |
| A rule for every plan or workflow | `policy/rules/*_test.rego` |
| What an agent may run | `AGENTS.md` first, then `guardrails/tests` |

Every test file must have `mock_provider "aws"`. Without it, `terraform test` creates real
infrastructure.

## Versions

Dependabot proposes new versions of the AWS provider and of the GitHub Actions. The tools in
`mise.toml` are raised by hand. After you change a provider version yourself, add the checksums for
every platform:

```bash
terraform -chdir=environments/dev providers lock -platform=linux_amd64 -platform=linux_arm64 -platform=darwin_arm64
```

Repeat that for `environments/prod` and `bootstrap`.
