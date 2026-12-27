# Rotate the app's AWS credentials

Rotate one environment at a time. The first slot in [app_iam.tf](../../iac/server/app_iam.tf)
sets the `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` GitHub secrets.
Keep secret keys out of logs and restrict access to state, plans, and the Docker host.

1. Pause app deploys. Add a new first slot, for example `["b", "a"]` in place
   of `["a"]`. Keep both keys active.
2. Run `mise run server:plan`. Expect one new key and two secret updates.
   Merge and wait for Server apply to succeed.
3. Resume deploys and redeploy. Confirm the app uses the new key ID and test
   each AWS integration. For S3, upload, read, and delete a test photo.
   If a check fails, put the old slot first, wait for Server apply, and redeploy.
4. After verification, remove the old slot. Confirm the plan deletes only the
   old key, merge, and verify Server apply revokes it.

See the [AWS access key rotation procedure](https://docs.aws.amazon.com/IAM/latest/UserGuide/id-credentials-access-keys-update.html).
