# Contributing

1. Create a branch.
2. Write the test first, and see it fail for the reason you expect.
3. Make the change, then run `mise run check`.
4. Open a pull request. CI runs the same checks and lists what the mock plans would create.

AI agents follow [AGENTS.md](AGENTS.md) as well.

## Where a test belongs

| You change | Test it in |
|---|---|
| A module | `<cloud>/modules/<name>/tests` |
| What an environment contains | `<cloud>/environments/<name>/tests` |
| A rule for every plan or workflow | `policy/rules/*_test.rego` |
| What an agent may run | `AGENTS.md` first, then `guardrails/tests` |

Every test file must mock the provider of its cloud, with `mock_provider "aws"` or
`mock_provider "azurerm"`. Without it, `terraform test` creates real infrastructure.

## Versions

Dependabot proposes new versions of the providers and of the GitHub Actions. The tools in
`mise.toml` are raised by hand. After you change a provider version yourself, add the checksums for
every platform:

```bash
terraform -chdir=aws/environments/dev providers lock -platform=linux_amd64 -platform=linux_arm64 -platform=darwin_arm64
```

Repeat that for the other directories that have a `.terraform.lock.hcl`.
