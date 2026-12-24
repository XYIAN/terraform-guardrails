mock_resource "aws_s3_bucket" {
  defaults = {
    id                          = "mock-bucket"
    arn                         = "arn:aws:s3:::mock-bucket"
    bucket_regional_domain_name = "mock-bucket.s3.eu-west-1.amazonaws.com"
  }
}

mock_resource "aws_kms_key" {
  defaults = {
    arn = "arn:aws:kms:eu-west-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  }
}

mock_resource "aws_cloudfront_distribution" {
  defaults = {
    id          = "EMOCKDISTRIBUTION"
    arn         = "arn:aws:cloudfront::111111111111:distribution/EMOCKDISTRIBUTION"
    domain_name = "mock.cloudfront.net"
  }
}

mock_resource "aws_iam_openid_connect_provider" {
  defaults = {
    arn = "arn:aws:iam::111111111111:oidc-provider/token.actions.githubusercontent.com"
  }
}

mock_resource "aws_iam_policy" {
  defaults = {
    arn = "arn:aws:iam::111111111111:policy/mock-policy"
  }
}

mock_resource "aws_iam_role" {
  defaults = {
    arn = "arn:aws:iam::111111111111:role/mock-role"
  }
}

mock_data "aws_caller_identity" {
  defaults = {
    account_id = "111111111111"
  }
}

mock_resource "aws_cloudfront_origin_access_control" {
  defaults = {
    id = "EMOCKACCESSCONTROL"
  }
}

mock_data "aws_cloudfront_response_headers_policy" {
  defaults = {
    id = "mock-security-headers"
  }
}
