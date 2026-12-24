#!/usr/bin/env bash

# CodeDeploy AfterInstall
#
# 1. Link the host .env into the release (compose reads ./.env).
# 2. Validate Docker Compose configuration.
# 3. Pull public service images.
# 4. Build Backend and Email images locally on EC2.
# 5. Dev only: start the PostgreSQL container.
#
# Migrations run next, in scripts/migrate.sh (same AfterInstall hook).
# Existing running containers are NOT restarted in this hook.
# ApplicationStart handles starting the new release.

set -Eeuo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/common.sh"

log "Starting AfterInstall deployment preparation."

# --------------------------------------------------
# 1. Link .env and validate Compose configuration
# --------------------------------------------------

ln -sfn "$ENV_FILE" "$RELEASE_DIR/.env"

log "Validating Docker Compose configuration."

compose config --quiet \
  || fail "docker-compose.yml is invalid. Check the deployment .env."

# --------------------------------------------------
# 2. Pull public service images
# --------------------------------------------------

log "Pulling public service images."

# No service list: pulls every enabled one (db too when ENVIRONMENT=dev).
compose pull --quiet --ignore-buildable \
  || fail "Docker image pull failed."

# --------------------------------------------------
# 3. Build images on EC2 (backend, email-worker)
# --------------------------------------------------

log "Building application images."

# Both backend slots share one image, so build it once (via backend-blue).
# Building both slots in parallel fails with "image ... already exists".
compose build backend-blue email-worker \
  || fail "Docker image build failed."

# --------------------------------------------------
# 4. Dev only: start the PostgreSQL container
# --------------------------------------------------

# migrate.sh connects to it on 127.0.0.1:5432, so it must be up first.
# prod uses RDS, which is always running.
if is_dev; then
  log "Starting the local PostgreSQL container."
  compose up -d --wait db \
    || fail "PostgreSQL container did not become healthy."
fi

log "AfterInstall completed successfully."
