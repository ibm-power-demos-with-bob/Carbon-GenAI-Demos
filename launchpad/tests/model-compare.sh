#!/bin/bash
# Compare Ollama models on an invoice extraction prompt (flattened two-column layout, the case where granite4 micro swapped
# vendor and consignee). Run ON the VM, one model at a time (CPU only, do not run while a demo is in use).
# usage: bash model-compare.sh granite4:latest granite4.2:3b granite4.2:8b
# Env: THINK_MODES="default false" (which `think` settings to try for each model), NUM_PREDICT=600
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
URL="${OLLAMA_URL:-http://localhost:11434}"
NUM_PREDICT="${NUM_PREDICT:-600}"
THINK_MODES="${THINK_MODES:-default false}"

read -r -d '' DOC <<'EOF'
RECHNUNG Nr. 2026-0026          Datum: 12.03.2026
Lieferant                       Rechnungsempfaenger
Alpenmetall GmbH                Nordwind Logistik AG
Hauptstr. 12, 80331 Muenchen    Hafenallee 5, 20457 Hamburg
USt-IdNr. DE123456789           USt-IdNr. DE987654321
Pos  Beschreibung          Menge  Einzelpreis   Betrag
1    Stahltraeger HEB 200  80     12,50 EUR     1.000,00 EUR
Netto 1.000,00 EUR   MwSt 19% 190,00 EUR   Brutto 1.190,00 EUR
Zahlbar bis 11.04.2026
EOF

PROMPT="Extract the invoice below into JSON with exactly these keys: invoice_number, invoice_date, vendor_name, customer_name, line_item_description, quantity, unit_price, net_total, vat_amount, gross_total, currency, due_date. The vendor is the party under the heading Lieferant (supplier); the customer is under Rechnungsempfaenger. Dates as YYYY-MM-DD, numbers as plain numbers. Reply with JSON only.

${DOC}"

for model in "$@"; do
  for think in $THINK_MODES; do
    if [ "$think" = default ]; then T=""; else T=",\"think\":${think}"; fi
    body="$(jq -n --arg m "$model" --arg p "$PROMPT" --argjson n "$NUM_PREDICT" \
      '{model:$m,stream:false,format:"json",options:{temperature:0,num_predict:$n},messages:[{role:"user",content:$p}]}')"
    [ -z "$T" ] || body="$(printf '%s' "$body" | jq -c ". + {think:${think}}")"
    start=$(date +%s)
    out="$(curl -sS --max-time 900 "$URL/api/chat" -d "$body" 2>&1)"
    secs=$(( $(date +%s) - start ))
    content="$(printf '%s' "$out" | jq -r '.message.content // empty' 2>/dev/null)"
    thinking="$(printf '%s' "$out" | jq -r '(.message.thinking // "") | length' 2>/dev/null)"
    toks="$(printf '%s' "$out" | jq -r '.eval_count // 0' 2>/dev/null)"
    evns="$(printf '%s' "$out" | jq -r '.eval_duration // 1' 2>/dev/null)"
    tps="$(awk -v t="$toks" -v d="$evns" 'BEGIN{printf "%.1f", (d>0? t/(d/1e9):0)}')"
    leak=no; printf '%s' "$content" | grep -q '<think>' && leak=yes
    echo "=== model=$model think=$think wall=${secs}s out_tokens=$toks tok/s=$tps think_chars=$thinking think_tag_in_content=$leak"
    printf '%s' "$content" | jq -c '{invoice_number,vendor_name,customer_name,quantity,unit_price,net_total,gross_total,due_date}' 2>/dev/null \
      || printf '%s\n' "$content" | head -c 400
    echo
  done
done
echo END
