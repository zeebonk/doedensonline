# Legacy photo inventory and consistency report

The inventory identifies usable photo sources and recovery work before the
[Active Storage migration](https://github.com/zeebonk/doedensonline/issues/214).
Track rollout progress in that issue. Keep reports, recovered photos, and
detailed recovery decisions in private operator storage.

## Run the inventory

Run the inventory after the preflight image deploys to dev from master. Review
the dev report before releasing the change to prod and repeating the inventory
and review there. Use the SSH host configured for deployment. The task checks
that the serving container mounts all three legacy directories and records its
image tag. Run one inventory at a time per environment.

```sh
umask 077
report_dir="$HOME/doedensonline-legacy-inventory"
mkdir -p "$report_dir"
mise run pictures:inventory_legacy dev --ssh-host "$DEPLOY_SSH_HOST" \
  > "$(mktemp "$report_dir/dev.XXXXXX")"
```

After the production release, run the same task from the same shell for prod.

```sh
mise run pictures:inventory_legacy prod --ssh-host "$DEPLOY_SSH_HOST" \
  > "$(mktemp "$report_dir/prod.XXXXXX")"
```

For a local Compose instance, run `mise run pictures:inventory_legacy local`
against the running app.

The JSON Lines report starts with an `inventory` record and ends with a
`summary` of picture counts by recommended action and the number of unreferenced
entries. Check the exit status and the final record before relying on a report.
A successful scan can still report unresolved pictures. Refresh the inventory
during the write pause before backfill.

## Review sources and recover missing large photos

Each `picture` record includes the row and album IDs, the filename, and any
available source checks with dimensions and SHA-256. Review blank, unsafe, and
shared names manually. Use a valid large as the source for all sizes, even when
a thumbnail is corrupt or missing.

For every unusable large, look for a valid large JPEG in backups first. Restore
the backup to an isolated recovery location and compare the environment, album,
row, and filename against the backup database and live report. Use available
thumbnails to confirm the content matches. Record the backup identity, checksum,
and review decision. Keep recovered files outside the live directories.

If identity is uncertain, keep the row and resolve it manually. When no large
can be recovered, mark a valid medium as degraded or obtain manual approval to
use a valid small as degraded.

## Preserve unreferenced files

Use the `unreferenced` records to preserve a separate private copy for review.
Keep the environment and size with each copy, verify regular-file checksums,
and preserve symlinks as links without following them. Review directory entries
as a unit. Leave live files and picture rows in place throughout preflight.

Record the image tags, checks, and recovery decisions for both environments
before moving to S3 access provisioning.
