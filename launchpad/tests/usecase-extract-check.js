// Feasibility check for the page-to-service map: run every Carbon demo tab's default data (carbon-ui/src/app/*/defaults.js,
// entextract scenarios) through the stock Launchpad Extract API and record the result.
// usage: node launchpad/tests/usecase-extract-check.js <extract-base-url> [page-filter]
//   e.g. node launchpad/tests/usecase-extract-check.js https://extract-api-<slug>.<ip>.nip.io:8443 convintel
// Writes launchpad/tests/usecase-extract-results.json (appended per dataset, so a crash keeps what was done).
// NODE_TLS_REJECT_UNAUTHORIZED=0 is set because the catalog cert is self-signed.
process.env.NODE_TLS_REJECT_UNAUTHORIZED = "0";
const fs = require("fs");
const path = require("path");

const base = (process.argv[2] || "").replace(/\/+$/, "");
const filter = process.argv[3] || "";
if (!base) { console.error("usage: node usecase-extract-check.js <extract-base-url> [page-filter]"); process.exit(1); }

const APP = path.join(__dirname, "..", "..", "carbon-ui", "src", "app");
const OUT = path.join(__dirname, "usecase-extract-results.json");
const FILES = {
  briefbuilder: ["defaults.js"], convintel: ["defaults.js"], rfpassistant: ["defaults.js"],
  talentacquisition: ["defaults.js"], piiextract: ["defaults.js"],
  entextract: ["defaults.js", "it-ops-emails.js", "logistics-quote.js"],
};

const toKey = (s) => s.trim().toLowerCase().replace(/\s+/g, "_").replace(/[^\w]/g, "");

// The source files are ES modules inside a CommonJS-typed folder: turn `export const X =` into exports.X =.
function load(file) {
  const code = fs.readFileSync(file, "utf8").replace(/export const (\w+)\s*=/g, "exports.$1 =").replace(/export (function|default)/g, "$1");
  const exports = {};
  new Function("exports", code)(exports);
  return exports;
}

// Collect every object that has an `entities` array and some text, however deeply nested (IT_OPS_SCENARIOS holds several).
function datasets(obj, name, out = []) {
  if (obj && typeof obj === "object") {
    const text = obj.free_form_text ?? obj.email;
    if (Array.isArray(obj.entities) && typeof text === "string") out.push({ name, text, entities: obj.entities });
    else for (const [k, v] of Object.entries(obj)) if (typeof v === "object") datasets(v, `${name}.${k}`, out);
  }
  return out;
}

function schemaFor(entities) {
  const properties = {};
  for (const e of entities) {
    if (!e.label || !e.label.trim()) continue;
    properties[toKey(e.label)] = { type: "string", description: (e.definition || "").trim() || "No definition supplied." };
  }
  return { type: "object", properties };
}

async function main() {
  const results = fs.existsSync(OUT) && filter ? JSON.parse(fs.readFileSync(OUT, "utf8")) : [];
  for (const [page, files] of Object.entries(FILES)) {
    if (filter && page !== filter) continue;
    for (const f of files) {
      const mod = load(path.join(APP, page, f));
      for (const [exp, val] of Object.entries(mod)) {
        for (const ds of datasets(val, `${page}/${exp}`)) {
          const schema = schemaFor(ds.entities);
          const t0 = Date.now();
          const rec = { dataset: ds.name, fields: Object.keys(schema.properties).length, chars: ds.text.length };
          try {
            const r = await fetch(`${base}/v1/extract`, {
              method: "POST", headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ text: ds.text, json_schema: schema }), signal: AbortSignal.timeout(300_000),
            });
            const body = await r.text();
            rec.status = r.status;
            try { const j = JSON.parse(body); rec.extraction = j.data?.extraction ?? j.data ?? j; rec.usage = j.usage; } catch { rec.raw = body.slice(0, 500); }
          } catch (e) { rec.error = String(e.message || e); }
          rec.seconds = +((Date.now() - t0) / 1000).toFixed(1);
          results.push(rec);
          fs.writeFileSync(OUT, JSON.stringify(results, null, 2));
          console.log(`${ds.name}: HTTP ${rec.status ?? "-"} ${rec.seconds}s ${rec.fields} fields${rec.error ? " ERROR " + rec.error : ""}`);
        }
      }
    }
  }
}
main();
