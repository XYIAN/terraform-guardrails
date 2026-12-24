mock_provider "azurerm" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  location = "westus2"
}

run "names_everything_after_the_environment" {
  command = plan

  assert {
    condition     = data.azurerm_resource_group.this.name == "guardrails-dev"
    error_message = "The environment must stay in its own resource group."
  }

  assert {
    condition     = startswith(output.storage_account_name, "guardrailsdev")
    error_message = "The account must carry the name of its environment."
  }
}

run "keeps_documents_as_long_as_dev_needs" {
  command = plan

  assert {
    condition     = module.document_store.retention_days == 7 && module.document_store.replication_type == "LRS"
    error_message = "The documents must survive what dev needs them to survive."
  }
}
