# Runbook

For people. Agents stop at the pull request.

## Make a change

| Step | Who | What |
|---|---|---|
| 1. Plan | Author | Open a pull request. CI lists what the mock plans would create |
| 2. Review | Reviewer | Read the code and CI, then merge |
| 3. Start | Reviewer | **Actions → Apply → Run workflow**, on `main`, for `dev` |
| 4. Approve | Somebody else | Read the plan on the page of the run, then approve or reject it |
| 5. Verify | Reviewer | See below. Then repeat steps 3 to 5 for `prod` |

### Before you approve

- Does the plan change only what the pull request described?
- Does it say **destroy** or **replace** anywhere? Reject it unless that was the purpose.
- Read each line under "Values that no policy could check".
- Is the plan older than an hour? Reject it and start again.

### Verify

1. The run is green, and its last lines count the changes that the plan announced.
2. `curl -I <site_url>` answers over HTTPS with a `strict-transport-security` header. `site_url` is in
   the output of the run.
3. Start the workflow again for the same environment. The new plan says "No changes". Reject it.

## Undo a change

1. Revert the pull request.
2. Merge the revert and follow the same steps.

| Problem | What to do |
|---|---|
| The apply stopped halfway | Fix the cause and start the workflow again. Terraform saved what it finished |
| "Saved plan is stale" | Something changed after the plan. Start the workflow again |
| A page was deleted or overwritten | Restore an older version of the object in S3: 7 days in `dev`, 90 in `prod` |
| The state is damaged | Stop all runs, then restore an older version of `<environment>/terraform.tfstate` in the state bucket |
| "Error acquiring the state lock" | Check that no run is active. Only then remove the lock: `terraform force-unlock <id>` |
| A resource must be deleted | Remove it from the code. A person with administrator access applies that change, because the apply role cannot delete |

The last three need administrator access to AWS. Do them with a second person watching, and write down
what you did in the pull request.

## First setup

Once per AWS account, by a person with administrator access. Nobody has followed these steps against a
real account yet.

### 1. AWS

The state bucket cannot hold the state of its own creation until it exists, so this starts with a
local state and moves it.

```bash
cd bootstrap
printf 'terraform {\n  backend "local" {}\n}\n' > backend_override.tf
export TF_VAR_github_repository="$(gh api repos/OWNER/REPOSITORY --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"')"
terraform init
terraform apply
```

The numbers in the name are how GitHub names repositories created after 15 July 2026 in its tokens.
For an older one, use `OWNER/REPOSITORY`.

Copy [example.s3.tfbackend](example.s3.tfbackend) to `bootstrap/bootstrap.s3.tfbackend`. Fill in the
outputs, with `bootstrap/terraform.tfstate` as the key. Then move the state:

```bash
rm backend_override.tf
terraform init -migrate-state -backend-config=bootstrap.s3.tfbackend
```

Check that `terraform plan` says "No changes", then delete the local `terraform.tfstate` files.

### 2. GitHub environments

| Environment | Branch | Required reviewers | `AWS_ROLE_ARN` |
|---|---|---|---|
| `dev-plan`, `prod-plan` | `main` only | None | From `plan_role_arns` |
| `dev`, `prod` | `main` only | At least one, with **Prevent self-review** on and **Allow administrators to bypass** off | From `apply_role_arns` |

GitHub offers required reviewers for private repositories only on its Enterprise plan. The apply
workflow stops if a rule for `dev` or `prod` is missing.

### 3. GitHub variables for the repository

| Variable | Value |
|---|---|
| `AWS_REGION` | Region of the state bucket and the environments |
| `STATE_BUCKET` | Output `state_bucket_name` |
| `STATE_KMS_KEY_ARN` | Output `state_kms_key_arn` |
| `SITE_REPOSITORY` | Repository that publishes the pages, in the same form as above |

None of these are secret.

### 4. The `main` branch

Add a ruleset for `main`: pull requests only, one approval, review from code owners, the check "Check
without an AWS account" must pass, and nobody can bypass it. Without the ruleset,
[CODEOWNERS](../.github/CODEOWNERS) only suggests reviewers.
