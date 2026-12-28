#!/bin/sh
set -eu

task=$1
environment=$2
ssh_host=$3
case "$environment" in
  local)
    exec docker compose exec -T -e PICTURES_MAINTENANCE=1 -e PICTURES_INVENTORY_ENVIRONMENT=local app bin/rails "pictures:$task"
    ;;
  dev|prod) ;;
  *) echo 'Expected local, dev or prod' >&2; exit 1 ;;
esac
if [ -z "$ssh_host" ]; then
  echo 'Pass --ssh-host for a hosted environment' >&2
  exit 1
fi

docker_host="ssh://root@$ssh_host"
container=$(docker --host "$docker_host" container inspect --format '{{.Id}}' "doedensonline-$environment")
image=$(docker --host "$docker_host" container inspect --format '{{.Image}}' "$container")
image_tags=$(docker --host "$docker_host" image inspect --format '{{range .RepoTags}}{{println .}}{{end}}' "$image")

case "$task" in
  inventory_legacy|migrate_to_active_storage)
    mounts=$(docker --host "$docker_host" container inspect --format '{{range .Mounts}}{{println .Source .Destination}}{{end}}' "$container")
    for size in small medium large; do
      if ! printf '%s\n' "$mounts" | grep -Fxq "/app-state/$environment/$size /app/public/images/$size"; then
        echo "Missing legacy $size mount in doedensonline-$environment" >&2
        exit 1
      fi
    done
    ;;
esac

exec docker --host "$docker_host" exec -i -e PICTURES_MAINTENANCE=1 \
  -e "PICTURES_INVENTORY_ENVIRONMENT=$environment" -e "PICTURES_INVENTORY_IMAGE=$image" -e "PICTURES_INVENTORY_IMAGE_TAGS=$image_tags" \
  "$container" bin/rails "pictures:$task"
