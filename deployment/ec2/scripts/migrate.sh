#!/bin/bash
# AfterInstall (second script): apply Alembic migrations from the EC2 host.
#
# Runs Alembic directly with uv (no Docker, no Compose), using the database
# URL from /opt/data-platform/.env, which BeforeInstall wrote from Secrets
# Manager. Runs after after_install.sh (images built, dev database up) and
# before ApplicationStart, so a failed migration stops the new release.
#
#   ENVIRONMENT=prod  POSTGRES_URL points to RDS; used as is.
#   ENVIRONMENT=dev   POSTGRES_URL uses host "db" (Docker network only); the
#                     host reaches the same container on 127.0.0.1:5432.

set -Eeuo pipefail
umask 077

. "$(dirname "$0")/common.sh"

# A rollback deploys an older revision. Do not run old migrations against a
# database that may already have a newer schema.
if is_rollback; then
  log "Rollback deployment detected. Skipping migrations."
  exit 0
fi

# --------------------------------------------------
# 1. uv (pinned, same version as backend-build.yml)
# --------------------------------------------------

UV_VERSION="0.13.9"

# Kept outside release/ so the Python install and package cache survive redeploys.
MIGRATE_DIR="$APP_DIR/migrate"
export UV_PROJECT_ENVIRONMENT="$MIGRATE_DIR/venv"
export UV_PYTHON_INSTALL_DIR="$MIGRATE_DIR/python"
export UV_CACHE_DIR="$MIGRATE_DIR/cache"

if ! /usr/local/bin/uv --version 2>/dev/null | grep -q " ${UV_VERSION}\b"; then
  command -v curl >/dev/null 2>&1 || fail "curl is not installed."
  log "Installing uv ${UV_VERSION}."
  curl -LsSf "https://astral.sh/uv/${UV_VERSION}/install.sh" \
    | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh \
    || fail "uv installation failed."
fi
UV=/usr/local/bin/uv

# --------------------------------------------------
# 2. Database URL (exported, never printed)
# --------------------------------------------------

DB_URL="$(read_env_var POSTGRES_URL)"
[ -n "$DB_URL" ] || fail "POSTGRES_URL is missing from $ENV_FILE."

if is_dev; then
  DB_URL="${DB_URL/@db:/@127.0.0.1:}"
fi

export POSTGRES_URL="$DB_URL"
unset DB_URL

# --------------------------------------------------
# 3. Python environment (same lock and extras as Dockerfile.api)
# --------------------------------------------------

cd "$RELEASE_DIR/src/api"

log "Syncing the migration environment (uv.lock)."
"$UV" sync --frozen --no-dev --extra visualization --quiet \
  || fail "uv sync failed."

# --------------------------------------------------
# 4. Check the chain, then upgrade
# --------------------------------------------------

heads="$("$UV" run --frozen alembic heads)" || fail "alembic heads failed."
head_count="$(grep -c '(head)' <<<"$heads" || true)"
[ "$head_count" -eq 1 ] || fail "Expected 1 Alembic head, found ${head_count}: ${heads}"

log "Database revision before: $("$UV" run --frozen alembic current 2>/dev/null | tail -n 1)"

log "Running alembic upgrade head."
"$UV" run --frozen alembic upgrade head \
  || fail "Alembic migration failed. ApplicationStart will not run."

log "Database revision after: $("$UV" run --frozen alembic current 2>/dev/null | tail -n 1)"
log "Migrations completed successfully."
