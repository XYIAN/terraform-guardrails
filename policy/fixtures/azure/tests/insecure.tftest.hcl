mock_provider "azurerm" {
  source          = "../../../azure/tests/mocks"
  override_during = plan
}

run "insecure" {
  command = plan
}
