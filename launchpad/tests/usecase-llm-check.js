// Run the ORIGINAL Carbon page prompts (carbon-ui/src/app/entextract/messages.js) against an OpenAI-compatible LLM endpoint
// (Ollama on the VM = what the llm--ollama Launchpad component forwards to) for the two IT-ops scenarios, where the Launchpad
// Extract API could not follow the judgement rules (true_priority).
// usage: node launchpad/tests/usecase-llm-check.js <openai-base-url e.g. http://localhost:11435/v1> [model]
const fs = require("fs");
const path = require("path");
const base = (process.argv[2] || "").replace(/\/+$/, "");
const model = process.argv[3] || "ibm-granite/granite-4.0-micro";
if (!base) { console.error("usage: node usecase-llm-check.js <openai-base-url> [model]"); process.exit(1); }
const APP = path.join(__dirname, "..", "..", "carbon-ui", "src", "app", "entextract");
const load = (f) => {
  const code = fs.readFileSync(path.join(APP, f), "utf8").replace(/export const (\w+)\s*=/g, "exports.$1 =").replace(/export function (\w+)/g, "exports.$1 = function $1").replace(/export \{[^}]*\};?/g, "");
  const exports = {}; new Function("exports", code)(exports); return exports;
};
(async () => {
  const { buildMessages } = load("messages.js");
  const scen = load("it-ops-emails.js").IT_OPS_SCENARIOS;
  for (const key of ["italian_emotional", "french_professional"]) {
    const s = scen[key];
    const messages = buildMessages({ free_form_text: s.email, entities: s.entities });
    const t0 = Date.now();
    const r = await fetch(`${base}/chat/completions`, { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ model, messages, stream: false, temperature: 0 }), signal: AbortSignal.timeout(300_000) });
    const j = await r.json();
    const text = j.choices?.[0]?.message?.content ?? JSON.stringify(j);
    console.log(`\n== ${key}: HTTP ${r.status} ${((Date.now() - t0) / 1000).toFixed(1)}s`);
    const m = text.match(/"true_priority"\s*:\s*"[^"]*"/); const b = text.match(/"business_impact"\s*:\s*"[^"]*"/);
    console.log(m ? m[0] : "(no true_priority)", "\n" + (b ? b[0] : "(no business_impact)"));
  }
})();
