locals {
  # The first slot is published to GitHub. Keep the old slot during rotation
  # until the serving app uses the new key.
  app_access_key_slots = {
    dev  = ["a"]
    prod = ["a"]
  }

  app_deploy_access_keys = {
    for environment, slots in local.app_access_key_slots :
    environment => aws_iam_access_key.app_runtime["${environment}/${slots[0]}"]
  }
}

resource "aws_iam_user" "app_runtime" {
  for_each = local.github_deploy_environments
  name     = "doedensonline-app-${each.key}"
  tags = {
    project     = "doedensonline"
    environment = each.key
  }
}

resource "aws_iam_access_key" "app_runtime" {
  for_each = merge([
    for environment, slots in local.app_access_key_slots : {
      for slot in slots : "${environment}/${slot}" => environment
    }
  ]...)

  user = aws_iam_user.app_runtime[each.value].name
}
