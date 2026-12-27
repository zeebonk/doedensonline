# Rotate album storage credentials

Rotate one environment at a time. The server and app states contain credential
material. Restrict access to both encrypted state objects, saved plans, and the
Docker host. Keep plans private and keep credentials out of outputs, logs,
tickets, and shared Docker inspection results.

1. Pause deploys to the target environment while Server updates its GitHub
   secrets. In `iac/server/storage_iam.tf`, add a new first slot and keep the
   old one. For example, change `["a"]` to `["b", "a"]`. The first slot supplies
   both GitHub secrets.
2. Review `mise run server:plan`. Expect one new key and two updated secrets
   for that environment. Keep both keys active. Merge and wait for Server
   apply to succeed before redeploying.
3. Resume deploys and redeploy the target environment with a compatible app
   image. Confirm the serving container uses the new key ID without logging it.
   Verify a test upload, image read, and deletion. If validation fails, restore
   the old slot to first place, wait for Server apply, and redeploy. Both keys
   remain active during validation.
4. After verification, remove the old slot. Review the plan for deletion of
   only the old key, merge, and confirm Server apply revokes it.

See the [AWS access key rotation procedure](https://docs.aws.amazon.com/IAM/latest/UserGuide/id-credentials-access-keys-update.html).
