mock_provider "aws" {
  source          = "../../../tests/mocks"
  override_during = plan
}

run "insecure" {
  command = plan
}
