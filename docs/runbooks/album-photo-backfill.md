# Album photo backfill

Finish the dev deployment, backfill, and browser checks before releasing to production. After the first S3 write, roll back to an Active Storage-compatible image. An older image requires exporting the new photos and restoring filenames, or restoring a matched database and file backup.

## Pause and inventory

Use the serving app container. Set `environment` to `dev` or `prod` and `ssh_host` to the deploy host. For Compose, use `local` and omit `--ssh-host`. Work in a private directory. Keep the same container running until writes resume.

```bash
umask 077
mise run pictures:pause_writes "$environment" --ssh-host "$ssh_host"
mise run pictures:inventory_legacy "$environment" --ssh-host "$ssh_host" > inventory.jsonl
```

The pause drains in-flight writes. Direct requests to create albums, add or delete pictures, delete albums, and delete users return 503. Browsing remains available. Avoid deployments during the pause.

## Backfill and verify

The backfill uses verified large files automatically. Review missing, shared, or degraded sources against the [inventory](legacy-photo-inventory.md) and try recovering missing large files first. The backfill uses a verified medium file when it has no large source. Small, shared and recovered sources require a review. Append one JSON line per approved exception to a copy of the inventory. Use the existing picture ID and filename, the chosen size (`large`, `medium`, `small`), the origin (`live` or `backup`), and the SHA-256 of the approved file.

```json
{"type":"review","id":42,"filename":"photo.jpg","size":"small","origin":"live","sha256":"<64 lowercase hex characters>","decision":"Only the small file survives and its identity is verified"}
```

Put each approved large backup in the serving container at `/app/tmp/photo-album-recovery/<id>-<sha256>` with directory mode `0700` and file mode `0600`. The backfill checks the selected bytes against the checksum and keeps the legacy files in place.

```bash
mise run pictures:migrate_to_active_storage "$environment" --ssh-host "$ssh_host" < reviewed.jsonl > manifest.jsonl
mise run pictures:verify_active_storage "$environment" --ssh-host "$ssh_host" < manifest.jsonl > verification.jsonl
```

Each task exits nonzero for unresolved pictures and reports their IDs. Keep the reports private. After interruption or a reviewed correction, refresh the inventory and rerun into a new manifest. Already attached pictures keep their attachments, and the task records their existing legacy provenance again.

## Resume

Check covers, grids, ColorBox, signed-out access, and last-picture protection. Resume writes when finished. If any pictures still need manual work, keep legacy URLs available and pause again for a retry. Require passing reports and browser checks in both environments before removing legacy support.

```bash
mise run pictures:resume_writes "$environment" --ssh-host "$ssh_host"
```
