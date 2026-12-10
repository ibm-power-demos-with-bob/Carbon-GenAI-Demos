// Follow-up to usecase-extract-check.js: can the two gaps be closed WITHOUT custom prompts (Extract has no instruction field)?
//  1. piiextract/PASSPORT_VERIFICATION returned 422 (null for absent fields): allow ["string","null"].
//  2. entextract IT-ops "italian_emotional": the original prompt rules (ignore sender panic, Medium for an unavailable report,
//     answer in English) are put into the field definitions instead.
// usage: node launchpad/tests/usecase-extract-fixes.js <extract-base-url>
process.env.NODE_TLS_REJECT_UNAUTHORIZED = "0";
const fs = require("fs");
const path = require("path");
const base = (process.argv[2] || "").replace(/\/+$/, "");
if (!base) { console.error("usage: node usecase-extract-fixes.js <extract-base-url>"); process.exit(1); }
const APP = path.join(__dirname, "..", "..", "carbon-ui", "src", "app");
const toKey = (s) => s.trim().toLowerCase().replace(/\s+/g, "_").replace(/[^\w]/g, "");
const load = (f) => {
  const code = fs.readFileSync(f, "utf8").replace(/export const (\w+)\s*=/g, "exports.$1 =").replace(/export (function|default)/g, "$1");
  const exports = {}; new Function("exports", code)(exports); return exports;
};

async function run(name, text, entities, { nullable = false, extraRules = {} } = {}) {
  const properties = {};
  for (const e of entities) {
    if (!e.label || !e.label.trim()) continue;
    const k = toKey(e.label);
    properties[k] = { type: nullable ? ["string", "null"] : "string", description: `${(e.definition || "").trim()} ${extraRules[k] || ""}`.trim() };
  }
  const t0 = Date.now();
  const r = await fetch(`${base}/v1/extract`, { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text, json_schema: { type: "object", properties } }), signal: AbortSignal.timeout(300_000) });
  const j = await r.json();
  console.log(`\n== ${name}: HTTP ${r.status} ${((Date.now() - t0) / 1000).toFixed(1)}s`);
  console.log(JSON.stringify(j.data?.extraction ?? j.data ?? j, null, 2));
}

(async () => {
  const pii = load(path.join(APP, "piiextract", "defaults.js")).PASSPORT_VERIFICATION;
  await run("passport (nullable)", pii.free_form_text, pii.entities, { nullable: true });

  const it = load(path.join(APP, "entextract", "it-ops-emails.js")).IT_OPS_SCENARIOS.italian_emotional;
  await run("italian_emotional + rules in definitions", it.email, it.entities, {
    extraRules: {
      business_impact: "Describe ONLY impact on company operations and workflows (delayed reports, shipments). Ignore the sender's personal job anxiety. Write in English.",
      true_priority: "Judge strictly by enterprise severity, not sender emotion: an unavailable internal reporting tool needed for a meeting is Medium. Critical is reserved for company-wide outages, safety hazards or regulatory shutdowns. One of Low, Medium, High, Critical.",
    },
  });
})();
