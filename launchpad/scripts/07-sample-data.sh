#!/bin/bash
# STEP 7 (Optional) - Ingest sample documents into Launchpad Digitize & OpenSearch vector database.
# Safe to re-run: documents are processed one by one; existing document IDs are skipped.
#
#   bash 07-sample-data.sh                     ingests sample PDFs from launchpad/sample-data/
#   LP_SAMPLE_DIR=/path/to/pdfs bash 07-...    ingests PDFs from a custom directory
#
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
step 7 "sample data ingestion (Digitize & RAG)"
need_cli

SAMPLE_DIR="${LP_SAMPLE_DIR:-$LP_DIR/sample-data}"
[ -d "$SAMPLE_DIR" ] || die "Sample data directory not found at $SAMPLE_DIR"

DIGITIZE_HOST="$(find_host "digitize-backend")"
[ -n "$DIGITIZE_HOST" ] || die "Digitize backend host not found (ensure rag1 or digitize1 is running)"
DIGITIZE_URL="https://${DIGITIZE_HOST}:${HTTPS_PORT}"

log "Digitize API: $DIGITIZE_URL"

# v0.5.0: Digitize needs a bearer token (valid max 1 h), so mint a fresh one per call rather than once for the whole run.
dcurl() { curl -k -H "Authorization: Bearer $(tok digitize)" "$@"; }

# Verify Digitize reachability
if ! dcurl -sf "$DIGITIZE_URL/v1/jobs" >/dev/null 2>&1; then
  die "Digitize API at $DIGITIZE_URL is not responding to /v1/jobs"
fi

# Collect PDFs
PDF_FILES=()
while IFS= read -r -d $'\0' f; do
  PDF_FILES+=("$f")
done < <(find "$SAMPLE_DIR" -maxdepth 1 -name "*.pdf" -print0 | sort -z)

[ "${#PDF_FILES[@]}" -gt 0 ] || die "No PDF files found in $SAMPLE_DIR"
log "Found ${#PDF_FILES[@]} PDF(s) to ingest in $SAMPLE_DIR"

INGESTED=0
SKIPPED=0
FAILED=0

# Query existing documents
EXISTING_DOCS="$(dcurl -s "$DIGITIZE_URL/v1/documents?limit=100" 2>/dev/null || echo "{}")"

for pdf in "${PDF_FILES[@]}"; do
  fname="$(basename "$pdf")"
  
  # Check if document with same filename already exists
  if echo "$EXISTING_DOCS" | grep -q "\"name\":\"$fname\""; then
    log "  [-] $fname already indexed in Digitize -> skipping"
    SKIPPED=$((SKIPPED + 1))
    continue
  fi

  log "  [+] Ingesting $fname (Docling parsing + OpenSearch vector indexing)..."
  T0=$(date +%s)

  # Submit ingestion job
  RESP="$(dcurl -s -X POST \
    -F "files=@$pdf" \
    "$DIGITIZE_URL/v1/jobs?operation=ingestion&output_format=json&job_name=sample-ingest-$fname" 2>/dev/null || true)"

  JOB_ID="$(echo "$RESP" | grep -oE '"job_id":"[a-f0-9-]+"' | cut -d'"' -f4 || true)"
  if [ -z "$JOB_ID" ]; then
    # Check if duplicate hash error (409)
    if echo "$RESP" | grep -qiE 'duplicate|already|locked|RESOURCE_LOCKED'; then
      log "      $fname already indexed (hash matched) -> skipping"
      SKIPPED=$((SKIPPED + 1))
      continue
    fi
    log "      ERROR: failed to create job for $fname: $(echo "$RESP" | head -c 120)"
    FAILED=$((FAILED + 1))
    continue
  fi

  # Poll job until completed (max $LP_INGEST_TIMEOUT s per PDF, default 600: 35-250 s measured on 8 shared cores)
  STATUS="pending"
  END=$(( $(date +%s) + ${LP_INGEST_TIMEOUT:-600} ))
  while [ "$(date +%s)" -lt "$END" ]; do
    JOB_INFO="$(dcurl -s "$DIGITIZE_URL/v1/jobs/$JOB_ID" 2>/dev/null || true)"
    STATUS="$(echo "$JOB_INFO" | grep -oE '"status":"[a-zA-Z_]+"' | head -n1 | cut -d'"' -f4 || true)"   # first match = job level (documents[] repeat it)
    
    if [ "$STATUS" = "completed" ]; then
      break
    elif [ "$STATUS" = "failed" ]; then
      log "      ERROR: Digitize job $JOB_ID failed: $(echo "$JOB_INFO" | head -c 160)"
      break
    fi
    sleep 3
  done

  SECS=$(( $(date +%s) - T0 ))
  if [ "$STATUS" = "completed" ]; then
    log "      ✓ $fname completed in ${SECS}s"
    INGESTED=$((INGESTED + 1))
  elif [ "$STATUS" = "failed" ]; then
    FAILED=$((FAILED + 1))
  else
    log "      WARNING: job timed out after ${SECS}s (last status: $STATUS)"
    FAILED=$((FAILED + 1))
  fi
done

log "Ingestion summary: $INGESTED ingested, $SKIPPED skipped (already present), $FAILED failed"

# Show total documents in Digitize
DOC_COUNT="$(dcurl -s "$DIGITIZE_URL/v1/documents?limit=1" 2>/dev/null | grep -oE '"total":[0-9]+' | cut -d':' -f2 || echo "unknown")"
log "Total documents in Digitize library: $DOC_COUNT"

DIGITIZE_UI_HOST="$(find_host "digitize-ui")"
CHAT_UI_HOST="$(find_host "chat-bot-ui")"

[ -n "$DIGITIZE_UI_HOST" ] && log "Digitize UI: https://${DIGITIZE_UI_HOST}:${HTTPS_PORT}/"
[ -n "$CHAT_UI_HOST" ] && log "Chat Q&A UI:  https://${CHAT_UI_HOST}:${HTTPS_PORT}/"

[ "$FAILED" -eq 0 ]
