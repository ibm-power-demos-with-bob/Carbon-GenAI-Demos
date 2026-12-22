#!/bin/bash
# Mint Launchpad v0.5.0 service tokens (digitize, extract) and copy them into the running invoice-review container(s).
#
# Why: v0.5.0 service APIs need a catalog-issued bearer token (max 1 h). The platform only lets the built-in service UIs
# (browser login) and built-in services (minted credential) obtain one; a custom bundle cannot. So this host script logs in
# as the catalog admin and hands short-lived tokens to the container, which reads them per request (pipeline.js).
# DEMO-GRADE: the tokens carry the admin identity. Run every ~20 min by a systemd user timer installed by 08-invoice-review.sh;
# also safe to run by hand.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_cli

CATALOG_API="https://catalog-api.${PUBLIC_IP}.nip.io:${HTTPS_PORT}"
[ -f "$PW_FILE" ] || die "$PW_FILE missing"
"$CLI" catalog login --server "$CATALOG_API" --username admin --insecure --password-stdin < "$PW_FILE" >/dev/null 2>&1 \
  || die "catalog login failed"

CTRS="$(podman ps --format '{{.Names}}' | grep -E '^invoice-review-.*-invoice-review$' || true)"
[ -n "$CTRS" ] || { log "no running invoice-review container - nothing to refresh"; exit 0; }

for ctr in $CTRS; do
  podman exec "$ctr" mkdir -p /tmp/svc-tokens </dev/null
  for svc in digitize extract; do
    t="$(tok "$svc")"
    [ -n "$t" ] || die "could not mint a $svc token"
    printf '%s' "$t" | podman exec -i "$ctr" sh -c "cat > /tmp/svc-tokens/$svc.tmp && mv /tmp/svc-tokens/$svc.tmp /tmp/svc-tokens/$svc"
  done
  log "refreshed digitize + extract tokens in $ctr"
done
