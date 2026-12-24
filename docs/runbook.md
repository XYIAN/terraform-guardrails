# Runbook

For people. Agents stop at the pull request.

## Make a change

| Step | Who | What |
|---|---|---|
| 1. Plan | Author | Open a pull request. CI lists what the mock plans would create |
| 2. Review | Reviewer | Read the code and CI, then merge |
| 3. Start | Reviewer | **Actions → Apply → Run workflow**, on `main`, for one cloud and `dev` |
| 4. Approve | Somebody else | Read the plan on the page of the run, then approve or reject it |
| 5. Verify | Reviewer | See below. Then repeat steps 3 to 5 for `prod` |

### Before you approve

- Does the plan change only what the pull request described?
- Does it change who has access: a policy, a role or a condition? Read that part twice.
- Look up each name under "Values that no policy could check" in the code.
- Is the plan older than an hour? Reject it and start again.

### Verify

1. The run is green, and its last lines count the changes that the plan announced.
2. **AWS:** `curl -I <site_url>` answers over HTTPS with a `strict-transport-security` header.
   **Azure:** `curl -I <documents_url>` from outside the network is refused. That also happens
   when the account is open, so check in the portal that public network access is disabled. Both
   addresses are in the output of the run.
3. Start the workflow again for the same environment. The new plan says "No changes". Cancel the run.

## Undo a change

If the change only altered something, revert the pull request, merge the revert and follow the same
steps.

If the change added something, undoing it means deleting. The workflow stops at such a plan, because it
never deletes. Merge the revert, and let a person with [administrator access](#administrator-access)
apply it from `main`, with a second person watching:

```bash
cd <cloud>/environments/<name>
terraform init -backend-config=<your file>
terraform plan -out=change.tfplan
terraform apply change.tfplan
```

Buckets, storage accounts and keys have `prevent_destroy`, so Terraform refuses to delete those until
that is removed too.

| Problem | What to do |
|---|---|
| The apply stopped halfway | Fix the cause and start the workflow again. Terraform saved what it finished |
| After that, the plan replaces something | Terraform marks a resource that it could not finish. If the resource is fine, an administrator runs `terraform untaint <address>` |
| "A resource with the ID already exists" | The cloud created it, but Terraform did not save that. An administrator runs `terraform import <address> <id>` |
| "Saved plan is stale" | Something changed after the plan. Start the workflow again |
| A page or document was deleted or overwritten | Restore an older version. They are kept for at least 7 days in `dev` and 90 in `prod` |
| The first apply on Azure fails with an error about the key vault | A new role can take some minutes to work. Start the workflow again |
| The state is damaged | Stop all runs, then restore an older version of its `terraform.tfstate` |
| "Error acquiring the state lock" | Check that no run is active. Only then remove the lock: `terraform force-unlock <id>` |

Do everything that needs an administrator with a second person watching, and write down what you did in
the pull request.

### Administrator access

- **AWS:** an administrator role in the account.
- **Azure:** Owner, Key Vault Crypto Officer and Storage Blob Data Contributor on the subscription.
  Owner alone cannot create a key or open the state. Remove the other two when you are done.

## First setup

Once per cloud, by a person with administrator access. Set up only the cloud you use. Nobody has
followed these steps against a real account yet.

The storage for the state cannot hold the state of its own creation until it exists, so each bootstrap
starts with a local state and moves it.

### 1. AWS

```bash
cd aws/bootstrap
printf 'terraform {\n  backend "local" {}\n}\n' > backend_override.tf
export TF_VAR_github_repository="$(gh api repos/OWNER/REPOSITORY --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"')"
terraform init
terraform apply
```

The numbers in the name are how GitHub names repositories created after 15 July 2026 in its tokens.
An older one that was renamed or transferred after that date uses them too. For any other, use
`OWNER/REPOSITORY`.

Copy [example.s3.tfbackend](example.s3.tfbackend) to `bootstrap.s3.tfbackend` in the same directory.
Fill in the outputs, with `bootstrap/terraform.tfstate` as the key. Then move the state:

```bash
rm backend_override.tf
terraform init -migrate-state -backend-config=bootstrap.s3.tfbackend
```

Check that `terraform plan` says "No changes", then delete the local `terraform.tfstate` files.

### 2. Azure

You need the three roles under [administrator access](#administrator-access).

```bash
cd azure/bootstrap
printf 'terraform {\n  backend "local" {}\n}\n' > backend_override.tf
export ARM_SUBSCRIPTION_ID=<your subscription>
export TF_VAR_github_repository=<as for AWS>
terraform init
terraform apply
```

If it fails with an error about the key vault, or with "could not find role", wait some minutes and
apply again: new roles take time to work.

Copy [example.azurerm.tfbackend](example.azurerm.tfbackend) to `bootstrap.azurerm.tfbackend` in the same
directory. Fill in the output, with `bootstrap` as the container. Then move the state as for AWS:

```bash
rm backend_override.tf
terraform init -migrate-state -backend-config=bootstrap.azurerm.tfbackend
```

Last, create an empty state for each environment. Terraform writes one the first time it opens a state
in Azure, and the plan identity may only read. For `dev` and then for `prod`, copy the example file to
`azure/environments/<name>/<name>.azurerm.tfbackend`, with `<name>` as the container, and run:

```bash
terraform -chdir=../environments/<name> init -backend-config=<name>.azurerm.tfbackend
```

### 3. GitHub environments

| Environment | Branch | Required reviewers | Variable |
|---|---|---|---|
| `aws-dev-plan`, `aws-prod-plan` | `main` only | None | `AWS_ROLE_ARN` from `plan_role_arns` |
| `aws-dev`, `aws-prod` | `main` only | At least one | `AWS_ROLE_ARN` from `apply_role_arns` |
| `azure-dev-plan`, `azure-prod-plan` | `main` only | None | `AZURE_CLIENT_ID` from `plan_client_ids` |
| `azure-dev`, `azure-prod` | `main` only | At least one | `AZURE_CLIENT_ID` from `apply_client_ids` |

- For the branch, choose **Selected branches and tags** and add `main`.
- Where there are reviewers, turn **Prevent self-review** on and **Allow administrators to bypass** off.

GitHub offers required reviewers for public repositories on every plan, and for private ones only on
its Enterprise plan. Reviewers need access to the repository, and whoever starts a run cannot approve it,
so you need two people.

The apply workflow stops if one of these rules is missing. To check them yourself, sign in with `gh` and
run this for each environment that has reviewers. It prints nothing if all is well:

```bash
scripts/check-approval.sh aws-dev
```

The repository that publishes the pages on AWS needs its own `dev` and `prod` environments, limited to
its `main` branch. Nothing here can check that.

### 4. GitHub variables for the repository

| Variable | Value |
|---|---|
| `AWS_REGION` | Region of the state bucket and the environments |
| `AWS_STATE_BUCKET` | Output `state_bucket_name` |
| `AWS_STATE_KMS_KEY_ARN` | Output `state_kms_key_arn` |
| `SITE_REPOSITORY` | Repository that publishes the pages, in the same form as above |
| `AZURE_LOCATION` | Region of the environments |
| `AZURE_STATE_ACCOUNT` | Output `state_storage_account_name` |
| `AZURE_SUBSCRIPTION_ID`, `AZURE_TENANT_ID` | Where the bootstrap ran |

None of these are secret.

### 5. The `main` branch

Add a ruleset for `main`: pull requests only, one approval, review from code owners, the check "Check
without a cloud account" must pass, and nobody can bypass it. Without the ruleset,
[CODEOWNERS](../.github/CODEOWNERS) only suggests reviewers.
