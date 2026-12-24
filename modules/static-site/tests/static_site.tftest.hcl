mock_provider "aws" {
  source          = "../../tests/mocks"
  override_during = plan
}

variables {
  bucket_name = "example-site"
}

run "serves_the_private_bucket_over_https_only" {
  command = plan

  assert {
    condition     = one(aws_cloudfront_distribution.this.default_cache_behavior).viewer_protocol_policy == "redirect-to-https"
    error_message = "Plain HTTP must be redirected."
  }

  assert {
    condition     = toset(one(aws_cloudfront_distribution.this.default_cache_behavior).allowed_methods) == toset(["GET", "HEAD"])
    error_message = "A static site only needs to be read."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this.origin).domain_name == "mock-bucket.s3.eu-west-1.amazonaws.com"
    error_message = "The site must be served from its own bucket."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this.origin).origin_access_control_id == "EMOCKACCESSCONTROL"
    error_message = "CloudFront must sign its requests to the bucket."
  }

  assert {
    condition     = aws_cloudfront_origin_access_control.this.signing_behavior == "always"
    error_message = "Every request to the bucket must be signed."
  }
}

run "sends_security_headers" {
  command = plan

  assert {
    condition     = one(aws_cloudfront_distribution.this.default_cache_behavior).response_headers_policy_id == "mock-security-headers"
    error_message = "Answers must carry the managed security headers."
  }
}

run "asks_for_the_managed_security_headers" {
  command = plan

  assert {
    condition     = data.aws_cloudfront_response_headers_policy.security.name == "Managed-SecurityHeadersPolicy"
    error_message = "The headers policy must be the one AWS maintains."
  }
}

run "refuses_an_unknown_price_class" {
  command = plan

  variables {
    price_class = "PriceClass_Cheap"
  }

  expect_failures = [var.price_class]
}
