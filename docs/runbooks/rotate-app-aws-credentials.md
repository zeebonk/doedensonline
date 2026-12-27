# Rotate the app's AWS credentials

Each environment has its own app IAM user. Add a scoped policy for each AWS
service the app uses with this identity. The first policy covers album storage.
GitHub stores the app's key in the `AWS_ACCESS_KEY_ID` and
`AWS_SECRET_ACCESS_KEY` environment secrets. Bucket provisioning wires them
through Terraform inputs to the app container. The deploy workflow's OIDC role
supplies credentials to the AWS provider.

Rotate one environment at a time. Restrict access to the encrypted server and app
state, saved plans, and Docker host. Keep credentials out of outputs, logs,
tickets, and shared Docker inspection results.

1. Pause deploys to the target environment while Server updates its GitHub
   secrets. In `iac/server/app_iam.tf`, add a new first slot and keep the
   old one. For example, change `["a"]` to `["b", "a"]`. The first slot supplies
   both GitHub secrets.
2. Review `mise run server:plan`. Expect one new key and two updated secrets
   for that environment. Keep both keys active. Merge and wait for Server
   apply to succeed before redeploying.
3. Resume deploys and redeploy the target environment with a compatible app
   image. Confirm the serving container uses the new key ID without logging it.
   Verify each AWS service the app uses. For album storage, test an upload, read,
   and deletion. If validation fails, restore the old slot to first place,
   wait for Server apply, and redeploy with the old key.
4. After verification, remove the old slot. Review the plan for deletion of
   only the old key, merge, and confirm Server apply revokes it.

See the [AWS access key rotation procedure](https://docs.aws.amazon.com/IAM/latest/UserGuide/id-credentials-access-keys-update.html).
