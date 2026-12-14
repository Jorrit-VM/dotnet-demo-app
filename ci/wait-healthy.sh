#!/bin/sh
# Wacht tot een container met een HEALTHCHECK "healthy" is (max. ~2 minuten).
# Gebruik: sh ci/wait-healthy.sh <containernaam>
set -eu

container="$1"

for i in $(seq 1 60); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$container")
  if [ "$status" = "healthy" ]; then
    echo "$container is healthy"
    exit 0
  fi
  echo "Wachten op $container ($status)..."
  sleep 2
done

echo "$container werd niet healthy, laatste logs:" >&2
docker logs --tail 30 "$container" >&2
exit 1