mock_provider "aws" {
  source          = "../../../aws/tests/mocks"
  override_during = plan
}

run "insecure" {
  command = plan
}
