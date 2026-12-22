#!/bin/bash
# Shared helpers for the Launchpad-on-Power recipe scripts. Source this file, do not run it.
# Everything environment-specific is derived at run time (no hard-coded user, uid, IP).

set -euo pipefail

LP_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LP_DIR="$(cd "$LP_SCRIPTS_DIR/.." && pwd)"

OS_USER="$(id -un)"
OS_UID="$(id -u)"
export XDG_RUNTIME_DIR="/run/user/${OS_UID}"          # needed for rootless podman over ssh / nohup
export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
export PATH="$HOME/bin:$PATH"

BASEDIR="${LP_BASEDIR:-$HOME/ai-services}"
HTTPS_PORT="${LP_HTTPS_PORT:-8443}"
PUBLIC_IP="${LP_PUBLIC_IP:-$(hostname -I | awk '{print $1}')}"
CLI_TAG="${LP_CLI_TAG:-v0.5.0}"
CLI="$HOME/bin/launchpad-cli"                          # symlink created by 02-build-cli.sh
APP_FLAGS=()                                           # application create flags (runtime auto-detected from worker in v0.5.0)
PW_FILE="$HOME/.launchpad-admin-pw"                    # catalog admin password, mode 600, never printed

# The alias must be a real Hugging Face repo name (the platform downloads that repo's weights, then LiteLLM calls Ollama).
# Default = Granite 4.2 3B (2026-12-11: same speed as Granite 4.0 Micro on 8 Power10 cores, and it follows the Extract judgement rules).
# Opt-in 8B: LP_OLLAMA_BASE_MODEL=granite4.2:8b LP_LLM_MODEL_ALIAS=ibm-granite/granite-4.2-8b (2.4x slower, 5.3 GB).
# Old default: LP_OLLAMA_BASE_MODEL=granite4:latest LP_LLM_MODEL_ALIAS=ibm-granite/granite-4.0-micro (bundle schema must list it).
LLM_MODEL_ALIAS="${LP_LLM_MODEL_ALIAS:-ibm-granite/granite-4.2-3b}"
OLLAMA_BASE_MODEL="${LP_OLLAMA_BASE_MODEL:-granite4.2:3b}"

STEP_TOTAL="${STEP_TOTAL:-6}"

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
step() { printf '\n[%s] ===== STEP %s/%s: %s =====\n' "$(date +%H:%M:%S)" "$1" "$STEP_TOTAL" "$2"; }
die()  { printf '[%s] ERROR: %s\n' "$(date +%H:%M:%S)" "$*" >&2; exit 1; }

need_cli() { [ -x "$CLI" ] || die "CLI not found at $CLI - run 02-build-cli.sh first"; }

# Poll a command until it succeeds. usage: wait_for <seconds> <description> <cmd...>
wait_for() {
  local secs="$1" what="$2"; shift 2
  local end=$(( $(date +%s) + secs ))
  until "$@" >/dev/null 2>&1; do
    [ "$(date +%s)" -lt "$end" ] || die "timed out after ${secs}s waiting for: $what"
    sleep 10
  done
  log "ok: $what"
}

# v0.5.0: service APIs need a short-lived bearer token (max 1 h) from the catalog session.
# usage: tok <service>   (extract | summarize | digitize | chat | similarity). Prints the token, nothing else.
tok() { "$CLI" catalog service-token --service "$1" 2>/dev/null </dev/null; }

# Print the (single) container/pod name matching a prefix, empty if none.
container_like() { podman ps -a --format '{{.Names}}' | grep -E "$1" | head -n1 || true; }
# `catalog bundle update` wants the bundle UUID, not the catalog ID. usage: bundle_uuid <catalog-id> (llm--ollama, invoice-review)
# The CLI writes its tables to stderr, hence 2>&1.
bundle_uuid() { "$CLI" catalog bundle list 2>&1 | awk -v c="$1" 'NR>1{for(i=2;i<=NF;i++) if($i==c && !found) found=$1} END{if(found) print found}'; }



# Discover the public nip.io host of a deployed service, e.g. find_host 'extract-api' (regex, without the per-app slug).
# VERIFIED 2026-12-10: `application info <app>` prints https://<service>-<slug>.<ip>.nip.io:<port> for every route
# (extract-api, summarize-api, chat-bot-ui, chat-bot-backend, digitize-ui, digitize-backend, similarity-api).
find_host() {
  local re="$1" out="" app pat
  pat="(${re})-[a-z0-9]+\.${PUBLIC_IP//./\\.}\.nip\.io"
  for app in $("$CLI" application ps 2>&1 | awk 'NR>2 && NF>=2 && $0 !~ /^─/{print $1}' | sort -u); do
    out="$("$CLI" application info "$app" 2>&1 | grep -oE "$pat" | head -n1 || true)"
    [ -z "$out" ] || break
  done
  printf '%s' "$out"
}
