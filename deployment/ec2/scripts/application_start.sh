#!/bin/bash
# ApplicationStart: zero-downtime backend release on one host (blue/green slots).
#   1. Update the supporting services (redis, typesense, email-worker, titiler).
#   2. Start the new backend in the idle slot and wait for /health.
#   3. Point the Nginx upstream at the new slot and reload (graceful).
#   4. Stop the old slot after in-flight requests have drained.
# If step 2 fails, Nginx is not touched and the old slot keeps serving.
. "$(dirname "$0")/common.sh"

NGINX_SITE=/etc/nginx/conf.d/data-platform.conf
DRAIN_SECONDS=10      # let requests already sent to the old slot finish
STOP_TIMEOUT=60       # then give the old backend this long to shut down

# --------------------------------------------------
# 1. Which slot is live? Read it from the installed Nginx site.
# --------------------------------------------------
# No slot marker yet (first release with slots) = the single backend on 8000,
# which is the blue port, so the new release goes to green.
live_port="$(grep -oE '127\.0\.0\.1:[0-9]+; # backend-slot' "$NGINX_SITE" 2>/dev/null \
  | grep -oE ':[0-9]+' | tr -d ':' || true)"
if [ "$live_port" = "8002" ]; then
  old_slot=backend-green; new_slot=backend-blue;  new_port=8000
else
  old_slot=backend-blue;  new_slot=backend-green; new_port=8002
fi
log "Live slot: $old_slot. Deploying to: $new_slot (127.0.0.1:$new_port)."

# --------------------------------------------------
# 2. Supporting services (recreated only if their image or config changed)
# --------------------------------------------------
# Wait only for what the backend needs healthy (same as its depends_on).
# typesense is "started" only: its curl healthcheck never passes in that image.
must_be_healthy=(redis email-worker)
if is_dev; then must_be_healthy+=(db); fi
compose up -d typesense titiler || fail "Could not start typesense/titiler."
compose up -d --wait "${must_be_healthy[@]}" || fail "Supporting services did not become healthy."

# --------------------------------------------------
# 3. New backend in the idle slot
# --------------------------------------------------
compose up -d --no-deps --force-recreate "$new_slot" || fail "Could not start $new_slot."

log "Waiting for $new_slot to report healthy."
healthy=false
for _ in $(seq 1 60); do
  if curl -fsS --max-time 5 "http://127.0.0.1:${new_port}/health" 2>/dev/null | grep -q '"healthy"'; then
    healthy=true; break
  fi
  sleep 3
done
if [ "$healthy" != true ]; then
  compose logs --tail 50 "$new_slot" || true
  compose stop "$new_slot" || true
  fail "$new_slot never became healthy; $old_slot is still serving."
fi

# --------------------------------------------------
# 4. Switch Nginx to the new slot
# --------------------------------------------------
sed -e "s#listen 80 default_server;#listen ${PROXY_PORT} default_server;#" \
    -e "s#127\.0\.0\.1:8000; \# backend-slot#127.0.0.1:${new_port}; \# backend-slot#" \
    "$RELEASE_DIR/nginx/data-platform.conf" >"$NGINX_SITE.new"
mv -f "$NGINX_SITE" "$NGINX_SITE.prev" 2>/dev/null || true
mv -f "$NGINX_SITE.new" "$NGINX_SITE"
if ! nginx -t; then
  # Put the previous site back so the old slot stays reachable.
  mv -f "$NGINX_SITE.prev" "$NGINX_SITE" 2>/dev/null || true
  fail "nginx -t failed; previous Nginx site restored."
fi
systemctl reload nginx || fail "Nginx reload failed."
rm -f "$NGINX_SITE.prev"
log "Nginx now sends /api to $new_slot."

# --------------------------------------------------
# 5. Retire the old slot
# --------------------------------------------------
sleep "$DRAIN_SECONDS"
compose stop -t "$STOP_TIMEOUT" "$old_slot" || log "WARN: could not stop $old_slot."

# One-time cleanup: the single "backend" service from before slots existed.
legacy="$(docker ps -aq \
  --filter "label=com.docker.compose.project=${COMPOSE_PROJECT}" \
  --filter "label=com.docker.compose.service=backend")"
if [ -n "$legacy" ]; then
  log "Removing the pre-slot backend container."
  docker stop -t "$STOP_TIMEOUT" $legacy >/dev/null || true
  docker rm $legacy >/dev/null || true
fi

log "Release live on $new_slot."
