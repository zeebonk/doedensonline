# Legacy photo inventory and consistency report

Identify usable sources and recovery work before migrating photos to Active
Storage. Keep reports, recovered photos, and recovery decisions in private
operator storage. Track rollout progress in [issue #214](https://github.com/zeebonk/doedensonline/issues/214).

## Run the inventory

Scan and review dev after the preflight image deploys from `master`. Set
`DEPLOY_SSH_HOST` to the deployment SSH host and run one scan at a time per
environment. The task verifies all three legacy mounts and records the serving
container's image ID and tags.

```sh
umask 077
report_dir="$HOME/doedensonline-legacy-inventory"
mkdir -p "$report_dir"
mise run pictures:inventory_legacy dev --ssh-host "$DEPLOY_SSH_HOST" \
  > "$(mktemp "$report_dir/dev.XXXXXX")"
```

After the prod release, repeat the scan and review for prod in the same shell.

```sh
mise run pictures:inventory_legacy prod --ssh-host "$DEPLOY_SSH_HOST" \
  > "$(mktemp "$report_dir/prod.XXXXXX")"
```

For local Compose, run `mise run pictures:inventory_legacy local` with the app running.

## Review the report

Check the exit status and final `summary` before using the JSON Lines report.
It starts with `inventory` and ends with counts by recommended action and a
total for unreferenced entries. Review unresolved pictures even when the task
succeeds. Refresh the report during the write pause before backfill.

Each `picture` record gives the row and album IDs, filename, and available
source checks, including dimensions and SHA-256 checksums.

- **Blank, unsafe, or shared filename** — review manually.
- **Valid large** — use it for all sizes, even if thumbnails are missing or corrupt.
- **Unusable large** — look for a valid large JPEG in backups. Restore to an
  isolated location outside the live directories. Check the environment, album,
  row, and filename against the backup database and live report. Compare
  available thumbnails to confirm the content. Record the backup identity,
  checksum, and decision.
- **No recoverable large** — mark a valid medium as degraded or get manual
  approval to use a valid small as degraded. Resolve uncertain matches manually.

Leave live files and picture rows in place throughout preflight.

## Preserve unreferenced files

Keep a separate private copy of each `unreferenced` entry with its environment
and size. Verify regular-file checksums, preserve symlinks without following
them, and review directory entries as a unit.

Record both environments' image tags, checks, and recovery decisions before
provisioning S3 access.
