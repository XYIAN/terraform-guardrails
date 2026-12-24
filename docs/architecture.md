# Architecture

## What gets created

```mermaid
flowchart LR
  visitor([Visitor]) -->|HTTPS| cdn

  subgraph env["One environment: dev or prod"]
    cdn[CloudFront] -->|signed requests| bucket[(Private S3 bucket)]
    deploy[Deploy role]
  end

  pages([Workflow of the site repository]) -->|short-lived token| deploy
  deploy -->|upload pages, clear cache| env

  subgraph boot["Bootstrap: once per account"]
    oidc[GitHub identity provider]
    state[(State bucket)] --- key[KMS key]
    planrole[Plan role per environment]
    applyrole[Apply role per environment]
  end

  applyrole -->|creates and changes| env
  planrole -->|reads| env
```

- **The bucket is private.** Only its own CloudFront distribution can read it, and visitors are sent
  to HTTPS.
- **No passwords or keys are stored.** GitHub proves which job is running, and AWS gives that job a
  role for at most an hour.
- **The deploy role is limited twice:** by its own policy, and by a permissions boundary that the
  apply role cannot change.

## Modules

| Module | Job |
|---|---|
| `private-bucket` | A bucket that is private, encrypted and versioned, with no setting to turn that off |
| `static-site` | CloudFront in front of a `private-bucket` |
| `github-oidc-role` | A role for one environment of one GitHub repository |

`dev` and `prod` use the same modules. They differ in how many CloudFront locations serve the site
and how long old pages can be restored.

## How a change reaches AWS

```mermaid
sequenceDiagram
  actor Author as Author (person or agent)
  participant CI
  actor Reviewer
  participant Apply as Apply workflow
  participant AWS

  Author->>CI: Pull request
  CI->>CI: Tests, policies and mock plans. No AWS access
  Reviewer->>CI: Review and merge into main
  Reviewer->>Apply: Start for dev or prod
  Apply->>AWS: Plan with a role that can only read
  Apply->>Apply: Check the plan against the policies
  Apply-->>Reviewer: Show the plan and wait
  Note over Reviewer,Apply: Somebody else than the person who started it approves
  Reviewer->>Apply: Approve
  Apply->>AWS: Apply exactly that plan
```

## State

Each environment has its own state in one bucket, encrypted with a key of our own. A lock file in the
same bucket stops two changes at once. Old versions of the state are kept for a year. See
[decision 2](decisions/0002-one-state-per-environment.md).

The settings are not in the code: `terraform init` needs a file that Git ignores.
[example.s3.tfbackend](example.s3.tfbackend) shows its content.

## What is deliberately not here

| Left out | What would change that |
|---|---|
| A workflow that destroys things | Nothing. Buckets, the key and the identity provider also refuse deletion in the code |
| Rights to delete infrastructure for the apply role | A resource that is removed often. Until then, a person with administrator access removes it |
| A domain name and certificate | A real site. The default certificate of CloudFront also accepts old TLS versions, so a real site should bring its own and require TLS 1.2 |
| Access logs and a web application firewall | Server code, forms or an audit duty |
| An AWS account per environment | More than one team, or data that needs protection. The roles are already separate |
| A search for changes made outside Terraform | A real account |
| Terragrunt, HCP Terraform or a module registry | More environments than are easy to read side by side |
