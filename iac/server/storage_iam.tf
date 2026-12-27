locals {
  # Keep the bucket names in sync with iac/app when it provisions storage.
  storage_bucket_arns = {
    for environment in keys(local.github_deploy_environments) :
    environment => "arn:aws:s3:::doedensonline-storage-${environment}"
  }

  # The first slot is published to GitHub. Keep the old slot during rotation
  # until the serving app uses the new key.
  storage_access_key_slots = {
    dev  = ["a"]
    prod = ["a"]
  }
}

data "aws_iam_policy_document" "ci_storage_provision" {
  for_each = local.github_deploy_environments

  statement {
    sid       = "CreateStorageBucket"
    actions   = ["s3:CreateBucket"]
    resources = [local.storage_bucket_arns[each.key]]

    condition {
      test     = "StringEquals"
      variable = "s3:LocationConstraint"
      values   = [local.region]
    }
  }

  # The AWS provider reads these bucket settings during refresh, including
  # settings that the app root does not configure. HeadBucket uses ListBucket.
  statement {
    sid = "ReadStorageBucket"
    actions = [
      "s3:GetAccelerateConfiguration",
      "s3:GetBucketAcl",
      "s3:GetBucketCORS",
      "s3:GetBucketLogging",
      "s3:GetBucketObjectLockConfiguration",
      "s3:GetBucketOwnershipControls",
      "s3:GetBucketPolicy",
      "s3:GetBucketPublicAccessBlock",
      "s3:GetBucketRequestPayment",
      "s3:GetBucketTagging",
      "s3:GetBucketVersioning",
      "s3:GetBucketWebsite",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:ListBucket",
      "s3:ListTagsForResource",
    ]
    resources = [local.storage_bucket_arns[each.key]]
  }

  statement {
    sid = "ConfigureStorageBucket"
    actions = [
      "s3:PutBucketOwnershipControls",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketTagging",
      "s3:PutBucketVersioning",
      "s3:PutEncryptionConfiguration",
      "s3:PutLifecycleConfiguration",
      "s3:TagResource",
      "s3:UntagResource",
    ]
    resources = [local.storage_bucket_arns[each.key]]
  }
}

resource "aws_iam_policy" "ci_storage_provision" {
  for_each = local.github_deploy_environments
  name     = "GitHubActionsStorageProvision-${each.key}"
  policy   = data.aws_iam_policy_document.ci_storage_provision[each.key].json
}

resource "aws_iam_user" "storage_runtime" {
  for_each = local.github_deploy_environments
  name     = "doedensonline-storage-${each.key}"
  tags = {
    project     = "doedensonline"
    environment = each.key
  }
}

data "aws_iam_policy_document" "storage_runtime" {
  for_each = local.github_deploy_environments

  statement {
    sid       = "ListStorageBucket"
    actions   = ["s3:ListBucket"]
    resources = [local.storage_bucket_arns[each.key]]
  }

  statement {
    sid       = "AccessStorageObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.storage_bucket_arns[each.key]}/*"]
  }
}

resource "aws_iam_user_policy" "storage_runtime" {
  for_each = local.github_deploy_environments
  name     = "AlbumPhotoStorage"
  user     = aws_iam_user.storage_runtime[each.key].name
  policy   = data.aws_iam_policy_document.storage_runtime[each.key].json
}

resource "aws_iam_access_key" "storage_runtime" {
  for_each = merge([
    for environment, slots in local.storage_access_key_slots : {
      for slot in slots : "${environment}/${slot}" => environment
    }
  ]...)

  user = aws_iam_user.storage_runtime[each.value].name
}
