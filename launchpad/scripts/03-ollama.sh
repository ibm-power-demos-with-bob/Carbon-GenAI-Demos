#!/bin/bash
# STEP 3 - host-level Ollama container with Granite 4.2 (3B default) and the model alias the platform expects. Idempotent.
# Containers reach it via http://host.containers.internal:11434 (NOT the public IP).
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
STEP_TOTAL=6
step 3 "Ollama + ${OLLAMA_BASE_MODEL}"

OLLAMA_IMAGE="${LP_OLLAMA_IMAGE:-icr.io/ppc64le-oss/ollama-ppc64le:v0.17.6}"
# Thread cap. Ollama's default (all 64 logical CPUs on 8 SMT-8 cores) is 3-40x slower on Power10 than 12-24 threads (measured
# 2026-12-11: granite4 micro 0.7 vs 32 tok/s, granite4.2:8b 7 vs 20 tok/s). 0 = no cap (not recommended).
NUM_THREAD="${LP_OLLAMA_NUM_THREAD:-16}"

if ! podman container exists ollama-service; then
  podman run -d --name ollama-service --restart always \
    -p 11434:11434 -e OLLAMA_HOST=0.0.0.0:11434 \
    -v ollama-models:/root/.ollama "$OLLAMA_IMAGE" serve
else
  podman start ollama-service >/dev/null 2>&1 || true
fi
wait_for 120 "Ollama API" curl -fsS http://localhost:11434/api/version

if ! podman exec ollama-service ollama list | grep -q "^${OLLAMA_BASE_MODEL}"; then
  log "pulling ${OLLAMA_BASE_MODEL}"
  podman exec ollama-service ollama pull "$OLLAMA_BASE_MODEL"
fi

if ! podman exec ollama-service ollama list | grep -q "^${LLM_MODEL_ALIAS}:"; then
  if [[ "$OLLAMA_BASE_MODEL" == granite4.2:* ]]; then
    # This Ollama build has no native Granite 4.2 renderer (it ships TEMPLATE "{{ .Prompt }}"): supply the ChatML template, thinking off.
    log "creating alias ${LLM_MODEL_ALIAS} from ${OLLAMA_BASE_MODEL} (ChatML template, thinking off, num_thread ${NUM_THREAD})"
    sed -e "s|__BASE__|${OLLAMA_BASE_MODEL}|" -e "s|__THREADS__|${NUM_THREAD}|" "$LP_DIR/ollama/granite4.2.Modelfile.tmpl" \
      | podman exec -i ollama-service sh -c 'cat > /tmp/Modelfile'
    podman exec ollama-service ollama create "$LLM_MODEL_ALIAS" -f /tmp/Modelfile
  elif [ "$NUM_THREAD" -gt 0 ]; then
    log "creating alias ${LLM_MODEL_ALIAS} with num_thread ${NUM_THREAD}"
    printf 'FROM %s\nPARAMETER num_thread %s\n' "$OLLAMA_BASE_MODEL" "$NUM_THREAD" \
      | podman exec -i ollama-service sh -c 'cat > /tmp/Modelfile'
    podman exec ollama-service ollama create "$LLM_MODEL_ALIAS" -f /tmp/Modelfile
  else
    log "creating alias ${LLM_MODEL_ALIAS} (ollama cp)"
    podman exec ollama-service ollama cp "$OLLAMA_BASE_MODEL" "$LLM_MODEL_ALIAS"
  fi
fi

log "quick generation test"
curl -fsS http://localhost:11434/api/generate \
  -d "{\"model\":\"${LLM_MODEL_ALIAS}\",\"prompt\":\"Say OK\",\"stream\":false}" | jq -r '.response' | head -c 200; echo
