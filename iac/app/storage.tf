module "storage" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.18.0"

  bucket        = "doedensonline-storage-${terraform.workspace}"
  force_destroy = false

  block_public_acls                = true
  ignore_public_acls               = true
  block_public_policy              = true
  restrict_public_buckets          = true
  skip_destroy_public_access_block = true

  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

  server_side_encryption_configuration = {
    rule = {
      apply_server_side_encryption_by_default = {
        sse_algorithm = "AES256"
      }
    }
  }

  versioning = {
    enabled = true
  }

  lifecycle_rule = [
    {
      id                                     = "abort-incomplete-multipart-uploads"
      enabled                                = true
      abort_incomplete_multipart_upload_days = 7
    },
  ]

  tags = {
    project     = "doedensonline"
    environment = terraform.workspace
  }
}
