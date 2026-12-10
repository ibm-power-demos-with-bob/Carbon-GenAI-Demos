#!/bin/bash
# STEP 9 (Optional) - the six Carbon demo pages as SIX SMALL catalog services (one bundle per page, one shared image).
# Idempotent. Needs the catalog up and logged in (step 4) and the llm--ollama bundle (step 3/4).
#
#   bash 09-usecase-pages.sh                       build the shared image + register all six bundles (no deploy)
#   bash 09-usecase-pages.sh deploy conv-intel     also deploy the named services (one or more ids), e.g. what the customer picked
#   LP_BUILD_USECASE_IMAGE=0 bash 09-...           skip the image build (image already on the VM)
#
# Service ids: entity-extract pii-extract conv-intel brief-builder rfp-assistant talent-acquisition
# Each service = bundle generated from launchpad/bundles/_usecase-template (placeholders @ID@ @NAME@ @PAGE@ @DESC@).
# The pages keep their original prompts and call the injected llm component (Ollama on Power) through a same-origin proxy.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
step 9 "use-case pages as separate services"
need_cli

IMAGE_TAG="localhost/usecase-page:0.1.0"
SERVICE_DIR="$LP_DIR/services/usecase-page"
TEMPLATE_DIR="$LP_DIR/bundles/_usecase-template"
CARBON_DIR="$(cd "$LP_DIR/../carbon-ui" && pwd)"
STAGE="${LP_USECASE_STAGE:-$HOME/.cache/usecase-build}"

# id|page|catalog name|description
USECASES=(
  "entity-extract|entextract|Entity Extract (demo)|Pulls structured entities (books, IT-ops emails in several languages, logistics quotes) out of free text with Granite on IBM Power."
  "pii-extract|piiextract|PII Extract (demo)|Finds personal data in customer tickets, ID document text and internal memos so it can be redacted for GDPR."
  "conv-intel|convintel|Conversation Intelligence (demo)|Turns sales calls, multilingual support calls and meeting transcripts into summaries, sentiment, decisions and actions."
  "brief-builder|briefbuilder|Brief Builder (demo)|Drafts structured marketing briefs for product launches, events and partner enablement from rough notes."
  "rfp-assistant|rfpassistant|RFP Assistant (demo)|Matches opportunities, drafts proposal sections and builds executive summaries and compliance matrices."
  "talent-acquisition|talentacquisition|Talent Acquisition (demo)|Writes job descriptions, summarises resumes and prepares candidate shortlists and interview packs."
)

field() { echo "$1" | cut -d'|' -f"$2"; }

# 1. Shared image
if [ "${LP_BUILD_USECASE_IMAGE:-1}" = 1 ]; then
  [ -d "$CARBON_DIR" ] || die "carbon-ui not found at $CARBON_DIR"
  log "staging build context in $STAGE"
  rm -rf "$STAGE"; mkdir -p "$STAGE/app"
  tar -C "$CARBON_DIR" --exclude=node_modules --exclude=.next --exclude='.ipynb_checkpoints' -cf - . | tar -C "$STAGE/app" -xf -
  cp -r "$SERVICE_DIR/overlay" "$STAGE/overlay"
  T0=$(date +%s)
  log "building $IMAGE_TAG on $(uname -m) (yarn install + next build, several minutes)"
  podman build -t "$IMAGE_TAG" -f "$SERVICE_DIR/Containerfile" "$STAGE" || die "failed to build $IMAGE_TAG"
  log "image built in $(( $(date +%s) - T0 ))s"
fi

# 2. Register one bundle per use case
register() {
  local id="$1" page="$2" name="$3" desc="$4" dir tar_file uuid
  dir="$STAGE/bundles/$id"; tar_file="/tmp/$id.tar.gz"
  rm -rf "$dir"; mkdir -p "$STAGE/bundles"; cp -r "$TEMPLATE_DIR" "$dir"
  # substitute placeholders in every file (| as sed delimiter; descriptions contain no |)
  find "$dir" -type f -exec sed -i -e "s|@ID@|$id|g" -e "s|@PAGE@|$page|g" -e "s|@NAME@|$name|g" -e "s|@DESC@|$desc|g" {} +
  tar -czf "$tar_file" -C "$STAGE/bundles" "$id" || die "failed to tar bundle $id"
  uuid="$(bundle_uuid "$id")"
  if [ -n "$uuid" ]; then
    log "bundle $id already registered -> updating"
    "$CLI" catalog bundle update "$uuid" --file "$tar_file" >/dev/null 2>&1 \
      || log "WARN: bundle update for $id returned non-zero (same version, or an app runs from it - delete the app first)"
  else
    log "creating catalog bundle $id"
    "$CLI" catalog bundle create --file "$tar_file" >/dev/null 2>&1 || die "failed to create bundle $id"
  fi
}
mkdir -p "$STAGE"
for u in "${USECASES[@]}"; do register "$(field "$u" 1)" "$(field "$u" 2)" "$(field "$u" 3)" "$(field "$u" 4)"; done
"$CLI" catalog bundle list 2>&1 | grep -E 'ID|entity-extract|pii-extract|conv-intel|brief-builder|rfp-assistant|talent-acquisition' || true

# 3. Deploy the ones asked for
if [ "${1:-}" = deploy ]; then
  shift
  [ "$#" -gt 0 ] || die "deploy needs at least one service id"
  for id in "$@"; do
    printf '%s\n' "${USECASES[@]}" | cut -d'|' -f1 | grep -qx "$id" || die "unknown service id: $id"
    app="${id}1"
    if "$CLI" application ps --runtime podman 2>&1 | grep -qw "$app"; then
      log "$app already exists - skipping create"
    else
      T0=$(date +%s)
      log "deploying $app"
      "$CLI" application create "$app" --template "$id" "${APP_FLAGS[@]}" --params llm.ollama=true || die "failed to create application $app"
      log "$app deployed in $(( $(date +%s) - T0 ))s"
    fi
    # podman 6.1.1 probe translation bug (see 08): fix a bare-curl healthcheck if present
    CTR="$(podman ps -a --format '{{.Names}}' | grep -E "^${app}-|^${id}-.*-${id}$" | head -n1 || true)"
    if [ -n "$CTR" ]; then
      TEST_CMD="$(podman inspect "$CTR" --format '{{json .Config.Healthcheck.Test}}' 2>/dev/null || true)"
      if echo "$TEST_CMD" | grep -q 'CMD-SHELL","curl"'; then
        log "applying healthcheck fix to $CTR"
        podman update --health-cmd 'curl -f http://localhost:8080/health || exit 1' --health-start-period 0s --health-retries 20 "$CTR"
      fi
    fi
    UI_HOST="$(find_host "$id")"
    [ -n "$UI_HOST" ] && log "$id UI: https://${UI_HOST}:${HTTPS_PORT}/" || log "Deployed $app. Check the catalog UI for the route link."
  done
fi

log "use-case pages step completed"
