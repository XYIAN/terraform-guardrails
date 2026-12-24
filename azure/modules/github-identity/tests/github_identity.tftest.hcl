mock_provider "azurerm" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  name                = "example-apply"
  resource_group_name = "example"
  location            = "westus2"
  github_repository   = "XYIAN@1/terraform-guardrails@2"
  github_environment  = "azure-prod"
}

run "trusts_one_environment_of_one_repository" {
  command = plan

  assert {
    condition     = azurerm_federated_identity_credential.this.subject == "repo:XYIAN@1/terraform-guardrails@2:environment:azure-prod"
    error_message = "The identity must trust exactly one GitHub environment."
  }

  assert {
    condition     = azurerm_federated_identity_credential.this.issuer == "https://token.actions.githubusercontent.com"
    error_message = "Only GitHub Actions may use the identity."
  }

  assert {
    condition     = azurerm_federated_identity_credential.this.audience == tolist(["api://AzureADTokenExchange"])
    error_message = "The token must be meant for Azure."
  }
}

run "refuses_wildcards" {
  command = plan

  variables {
    github_repository  = "XYIAN/*"
    github_environment = "*"
  }

  expect_failures = [var.github_repository, var.github_environment]
}
