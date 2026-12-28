# Retire legacy photo storage

Rehearse on dev first. Set `environment` to `dev` or `prod`, `ssh_host` to the deploy host, and `manifest` to the environment's protected backfill manifest. Work in a private directory outside the nightly PostgreSQL dump rotation.

## Before merge or release

1. Add a temporary [Cloudflare WAF block rule](https://developers.cloudflare.com/waf/custom-rules/create-dashboard/) for the target hostname. Confirm the public hostname rejects requests and drain in-flight requests. Use the existing Stage 3 write pause to drain photo writes before taking the recovery copy.
2. Verify every picture from the serving Stage 3 container with the legacy mounts in place. Stop on any error.
3. Save a fresh database dump, manifest, and archive of all three legacy directories. Check the archive and restore the dump into an isolated PostgreSQL 18 database. Compare picture and attachment counts and confirm that the restored picture table has its filename column. [PostgreSQL restore options](https://www.postgresql.org/docs/18/app-pgrestore.html)

```bash
set -eu
umask 077
case "$environment" in dev|prod) ;; *) exit 1 ;; esac
docker_host="ssh://root@$ssh_host"
docker --host "$docker_host" exec "doedensonline-$environment" bin/rails pictures:pause_writes
mise run pictures:verify_active_storage "$environment" --ssh-host "$ssh_host" < "$manifest" > before.jsonl
docker --host "$docker_host" exec "doedensonline-$environment-postgresql-backup" pg_dump -Fc > before.dump
docker --host "$docker_host" exec -i "doedensonline-$environment-postgresql-backup" pg_restore --list < before.dump > before.toc
ssh "root@$ssh_host" "tar -C /app-state/$environment -czf - small medium large" > legacy-images.tar.gz
gzip -t legacy-images.tar.gz
cp "$manifest" backfill-manifest.jsonl
shasum -a 256 before.dump legacy-images.tar.gz backfill-manifest.jsonl > recovery.sha256
```

The [Stage 3 runbook](https://github.com/zeebonk/doedensonline/blob/4835d4375a7f4997d0a9736aa29e91250bc88a81/docs/runbooks/album-photo-backfill.md) has the pause command. Keep the traffic block in place through deployment and verification.

## Deploy and verify

- Merge for dev or publish the production release only after the recovery copy passes validation. Review the plan for the app rollout and removal of the three mounts.
- Check container health and confirm the legacy mounts are gone. Run the same verifier with `backfill-manifest.jsonl` and save `after.jsonl`.
- Through an operator-only route, check covers, grids, ColorBox, signed-out access, and rejection of old static URLs. [Purge the Cloudflare cache by prefix](https://developers.cloudflare.com/cache/how-to/purge-cache/purge_by_prefix/) for `/images/small`, `/images/medium`, and `/images/large` on the target hostname. Reopen traffic after all checks pass and verify public health and the old URLs again.
- On failure, keep traffic blocked. Fix forward or restore the schema, filenames and legacy mounts before serving the Stage 3 image. The migration can restore filenames from verified blob provenance. Use the validated database dump and archive for recovery if needed. If you abort while serving Stage 3, resume its photo writes before reopening traffic.

## Close after two successful weeks

Confirm both environments are unmounted. Restore a dump with Active Storage tables in isolation, recover a deleted test object version with operator credentials, and display the photo. Keep a usable recovery copy and any unresolved orphans. Record storage, retained versions and transfer usage. Delete only the six verified legacy directories after those checks pass.
