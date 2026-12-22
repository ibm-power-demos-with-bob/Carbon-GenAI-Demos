#!/bin/bash
# STEP 8 (Optional) - Build, package, register, and deploy the custom `invoice-review` Carbon service bundle.
# Idempotent. Requires catalog to be up and logged in (step 4).
# Env knobs:
#   LP_BUILD_INVOICE_IMAGE=1 (default 1) - run `podman build` for the service image
#   LP_DEPLOY_INVOICE_APP=1   (default 1) - create application `invoice-review1`
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
step 8 "invoice-review custom service (Carbon UI + API)"
need_cli

IMAGE_TAG="localhost/invoice-review:0.3.0"
BUNDLE_DIR="$LP_DIR/bundles"
BUNDLE_NAME="invoice-review"
BUNDLE_TAR="/tmp/invoice-review.tar.gz"
SERVICE_DIR="$LP_DIR/services/invoice-review"

# 1. Build image locally if requested
if [ "${LP_BUILD_INVOICE_IMAGE:-1}" = 1 ]; then
  if [ -d "$SERVICE_DIR" ]; then
    log "building $IMAGE_TAG on $(uname -m)..."
    podman build -t "$IMAGE_TAG" "$SERVICE_DIR" || die "failed to build $IMAGE_TAG"
    log "image $IMAGE_TAG built successfully"
  else
    die "service directory not found at $SERVICE_DIR"
  fi
fi

# 2. Package bundle
log "packaging bundle archive $BUNDLE_TAR"
tar -czf "$BUNDLE_TAR" -C "$BUNDLE_DIR" "$BUNDLE_NAME" || die "failed to tar bundle"

# 3. Register bundle in catalog
if "$CLI" catalog bundle list 2>&1 | grep -qi 'invoice-review'; then
  log "bundle invoice-review already registered -> updating"
  "$CLI" catalog bundle update "$(bundle_uuid invoice-review)" --file "$BUNDLE_TAR" \
    || log "WARN: bundle update returned non-zero (app running from it? delete the app first)"
else
  log "creating catalog bundle invoice-review"
  "$CLI" catalog bundle create --file "$BUNDLE_TAR" || die "failed to create bundle in catalog"
fi

"$CLI" catalog bundle list

# 4. Deploy application if requested
APP_NAME="invoice-review1"
app_exists() { "$CLI" application ps 2>&1 | grep -qw "$1"; }

if [ "${LP_DEPLOY_INVOICE_APP:-1}" = 1 ]; then
  if app_exists "$APP_NAME"; then
    log "$APP_NAME already exists - skipping application create"
  else
    # Real extraction needs the stock Digitize and Extract apps (rag1, extract1 from step 5). Without them: mock mode.
    DIG_HOST="$(find_host 'digitize-backend')"; EXT_HOST="$(find_host 'extract-api')"
    PARAMS='llm.ollama=true'
    if [ -n "$DIG_HOST" ] && [ -n "$EXT_HOST" ]; then
      # Keys must be prefixed with the template name (see `application templates parameters --template invoice-review`);
      # unprefixed keys are silently ignored (VERIFIED 2026-12-10: app came up in mock mode).
      PARAMS="$PARAMS,${BUNDLE_NAME}.invoice.digitize_url=https://${DIG_HOST}:${HTTPS_PORT},${BUNDLE_NAME}.invoice.extract_url=https://${EXT_HOST}:${HTTPS_PORT}"
    else
      log "WARN: Digitize/Extract not found - deploying in mock mode (no upload)"
    fi
    log "deploying application $APP_NAME with --params $PARAMS"
    "$CLI" application create "$APP_NAME" --template "$BUNDLE_NAME" --params "$PARAMS" --model "llm=${LLM_MODEL_ALIAS}" \
      || die "failed to create application $APP_NAME"
  fi

  # Apply healthcheck fix if podman 6.1.1 probe translation bug affects this container
  CTR="$(podman ps -a --format '{{.Names}}' | grep -E "^${APP_NAME}-.*" | head -n1 || true)"
  if [ -n "$CTR" ]; then
    log "checking container $CTR"
    TEST_CMD="$(podman inspect "$CTR" --format '{{json .Config.Healthcheck.Test}}' 2>/dev/null || true)"
    if echo "$TEST_CMD" | grep -q 'CMD-SHELL","curl"'; then
      log "applying healthcheck fix to $CTR"
      podman update --health-cmd 'curl -f http://localhost:8080/health || exit 1' --health-start-period 0s --health-retries 20 "$CTR"
    fi
  fi

  # v0.5.0: give the container its Digitize/Extract tokens now, and keep them fresh (they last 1 h) with a user timer.
  # Custom bundles cannot obtain these tokens themselves - see scripts/refresh-service-tokens.sh. Only needed for real (non-mock) mode.
  if [ -n "$CTR" ] && [ -n "$(find_host 'digitize-backend')" ]; then
    bash "$LP_SCRIPTS_DIR/refresh-service-tokens.sh" || log "WARN: first token refresh failed - uploads will get 401 until the timer runs"
    UNIT_DIR="$HOME/.config/systemd/user"; mkdir -p "$UNIT_DIR"
    cat > "$UNIT_DIR/invoice-review-tokens.service" <<EOF
[Unit]
Description=Refresh Launchpad service tokens for invoice-review

[Service]
Type=oneshot
ExecStart=/bin/bash $LP_SCRIPTS_DIR/refresh-service-tokens.sh
EOF
    cat > "$UNIT_DIR/invoice-review-tokens.timer" <<EOF
[Unit]
Description=Refresh Launchpad service tokens for invoice-review every 20 minutes

[Timer]
OnStartupSec=2min
OnUnitActiveSec=20min

[Install]
WantedBy=timers.target
EOF
    systemctl --user daemon-reload
    systemctl --user enable --now invoice-review-tokens.timer
    log "token refresh timer active: systemctl --user list-timers invoice-review-tokens.timer"
  fi

  # Report UI and API URLs
  UI_HOST="$(find_host 'invoice-review')"   # host is invoice-review-<slug>.<ip>.nip.io (verified 2026-12-10)
  if [ -n "$UI_HOST" ]; then
    log "Invoice Review UI: https://${UI_HOST}:${HTTPS_PORT}/"
    log "Invoice Review API info: https://${UI_HOST}:${HTTPS_PORT}/api/info"
  else
    log "Deployed $APP_NAME. Check catalog UI for route link."
  fi
fi

log "invoice-review step completed"
