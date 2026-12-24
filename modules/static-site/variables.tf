variable "bucket_name" {
  description = "Name of the bucket that holds the pages."
  type        = string
  nullable    = false
}

variable "price_class" {
  description = "Which CloudFront locations serve the site. Fewer locations cost less."
  type        = string
  default     = "PriceClass_100"
  nullable    = false

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "Use PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "noncurrent_version_expiration_days" {
  description = "How long a replaced or deleted page can still be restored."
  type        = number
  default     = 30
  nullable    = false
}
