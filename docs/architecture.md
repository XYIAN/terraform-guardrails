# Architecture

## What gets created on AWS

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
- **The deploy role is limited twice:** by its own policy, and by a permissions boundary that the
  apply role cannot change.

## What gets created on Azure

```mermaid
flowchart LR
  subgraph env["One environment: a resource group for dev or prod"]
    subgraph net["Virtual network"]
      endpoint[Private endpoint]
    end
    dns[Private DNS zone] -.->|gives the private address| net
    endpoint --> storage[(Storage account)]
    vault[Key in Key Vault] -->|encrypts| storage
    app[Identity for the application] -->|reads and writes one container| storage
  end

  subgraph boot["Bootstrap: once per subscription"]
    state[(State account)] --- statekey[Key in Key Vault]
    planid[Plan identity per environment]
    applyid[Apply identity per environment]
  end

  applyid -->|creates and changes| env
  planid -->|reads| env
```

- **The documents have no public address.** The storage account refuses everything that does not come
  through the private endpoint.
- **There are no account keys.** Every request needs an identity with a role, also for the state.
- **The key is ours.** Azure Storage may use it to encrypt, through an identity that can do nothing
  else. It rotates every year, and a deleted key can be restored for 90 days.
- **The apply identity can give away only two roles,** because a condition limits it: writing documents
  and using the key.

The application itself is not here. It would run in the virtual network with the identity that is
ready for it.

## How a change reaches a cloud

```mermaid
sequenceDiagram
  actor Author as Author (person or agent)
  participant CI
  actor Reviewer
  participant Apply as Apply workflow
  participant Cloud

  Author->>CI: Pull request
  CI->>CI: Tests, policies and mock plans. No access to a cloud
  Reviewer->>CI: Review and merge into main
  Reviewer->>Apply: Start for one cloud and one environment
  Apply->>Apply: Stop if the approval is not set up
  Apply->>Cloud: Plan with an identity that can only read
  Apply->>Apply: Check the plan against the policies
  Apply-->>Reviewer: Show the plan and wait
  Note over Reviewer,Apply: Somebody else than the person who started it approves
  Reviewer->>Apply: Approve
  Apply->>Cloud: Apply exactly that plan
```

No password or key for a cloud is stored in GitHub. GitHub proves which job is running, and the cloud
gives that job a token that expires.

## State

Each environment has its own state, encrypted with a key of our own and locked while it changes. Old
versions are kept for a year or more. [Decision 2](decisions/0002-one-state-per-environment.md) compares the
two clouds.

The settings are not in the code: `terraform init` needs a file that Git ignores. See
[example.s3.tfbackend](example.s3.tfbackend) and
[example.azurerm.tfbackend](example.azurerm.tfbackend).

## What is deliberately not here

| Left out | What would change that |
|---|---|
| A workflow that deletes things | Nothing. The policies refuse every plan that deletes or replaces something, and a person with administrator access does it instead |
| A domain name and certificate | A real site. The default certificate of CloudFront also accepts old TLS versions, so a real site should bring its own and require TLS 1.2 |
| Access logs and a web application firewall | Server code, forms or an audit duty |
| A key vault without a public address | Runners inside our own network. The runners of GitHub must reach the vault to create the key, so it relies on roles alone |
| An account or subscription per environment | More than one team, or data that needs protection. The identities are already separate |
| A search for changes made outside Terraform | A real account |
| One module for both clouds | Nothing. [Decision 3](decisions/0003-module-boundaries.md) says why |
| Terragrunt, HCP Terraform or a module registry | More environments than are easy to read side by side |
