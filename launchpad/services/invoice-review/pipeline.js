// Real extraction for invoice-review: Digitize (PDF -> markdown) then Extract (markdown -> invoice JSON).
// Both are stock Launchpad services reached over their public routes (URLs come from the deploy form).
// Verified on Power10 CPU (2026-12-10): digitize ~16 s + extract ~49 s for a one-page invoice with granite4 on Ollama.
// Node 22 built-ins only.

const fs = require("node:fs");

// Launchpad v0.5.0 service APIs need a catalog-issued bearer token (max 1 h). A custom bundle cannot obtain one itself,
// so launchpad/scripts/refresh-service-tokens.sh (host timer) writes fresh "digitize" and "extract" tokens into this dir.
// Read per request so a refreshed token is picked up without a restart. No file = no header (pre-v0.5.0 behaviour).
const TOKEN_DIR = process.env.SERVICE_TOKEN_DIR || "/tmp/svc-tokens";
function authHeader(url) {
  const svc = new URL(url).pathname.startsWith("/v1/extract") ? "extract" : "digitize";
  try { return { Authorization: `Bearer ${fs.readFileSync(`${TOKEN_DIR}/${svc}`, "utf8").trim()}` }; } catch { return {}; }
}

const DIGITIZE_TIMEOUT_MS = 5 * 60 * 1000;
const EXTRACT_TIMEOUT_MS = 10 * 60 * 1000;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Digitize flattens two-column layouts, so the hints below say who is who. Keep them short: prompt tokens are cheap, output tokens are not.
const party = (description) => ({
  type: "object",
  description,
  properties: {
    name: { type: "string" },
    address: { type: "string", description: "Street, postcode and city of this party only, on one line" },
    vatId: { type: "string", description: "VAT / tax ID of this party only" },
    country: { type: "string" },
  },
});

const SCHEMA = {
  type: "object",
  properties: {
    vendor: party("The seller who ISSUED the invoice (under 'Vendor' or 'From'). Only that company's own name, address and VAT ID."),
    shipTo: party("The customer receiving the goods ('Ship to' / consignee). Not the vendor."),
    billTo: party("The customer being billed ('Bill to' / buyer). Same as shipTo when the invoice has one combined 'Ship to / Bill to' block."),
    invoice: {
      type: "object",
      properties: {
        number: { type: "string", description: "Invoice number" },
        date: { type: "string", description: "Invoice date, ISO YYYY-MM-DD" },
        dueDate: { type: "string", description: "Payment due date, ISO YYYY-MM-DD" },
        currency: { type: "string", description: "ISO 4217 code, e.g. EUR, CHF" },
        paymentTerms: { type: "string" },
      },
    },
    lineItems: {
      type: "array",
      description: "One entry per row of the line item table",
      items: {
        type: "object",
        properties: {
          description: { type: "string" },
          quantity: { type: "string", description: "Number of units: the Qty column, digits only" },
          unitPrice: { type: "string", description: "Price of ONE unit" },
          vatRate: { type: "string", description: "VAT percentage, number only" },
          amount: { type: "string", description: "Line total excluding VAT" },
        },
      },
    },
    totals: {
      type: "object",
      properties: {
        net: { type: "string", description: "Total excluding VAT" },
        vat: { type: "string", description: "Total VAT amount" },
        gross: { type: "string", description: "Total including VAT" },
      },
    },
  },
};

const str = (v) => (v == null ? "" : String(v));
const normParty = (p) => ({ name: str(p?.name), address: str(p?.address), vatId: str(p?.vatId), country: str(p?.country) });

// The review UI reads every key directly, so always return the full shape, all strings.
function normalize(d) {
  const inv = d?.invoice || {};
  const tot = d?.totals || {};
  return {
    vendor: normParty(d?.vendor),
    shipTo: normParty(d?.shipTo),
    billTo: normParty(d?.billTo),
    invoice: { number: str(inv.number), date: str(inv.date), dueDate: str(inv.dueDate), currency: str(inv.currency), paymentTerms: str(inv.paymentTerms) },
    lineItems: (Array.isArray(d?.lineItems) ? d.lineItems : []).map((l) => ({
      description: str(l?.description), quantity: str(l?.quantity), unitPrice: str(l?.unitPrice), vatRate: str(l?.vatRate), amount: str(l?.amount),
    })),
    totals: { net: str(tot.net), vat: str(tot.vat), gross: str(tot.gross) },
  };
}

async function httpJson(url, opts, what) {
  const r = await fetch(url, { ...opts, headers: { ...authHeader(url), ...opts.headers } });
  const body = await r.text();
  if (!r.ok) throw new Error(`${what}: HTTP ${r.status} ${body.slice(0, 200)}`);
  try { return JSON.parse(body); } catch { throw new Error(`${what}: invalid JSON response`); }
}

// Flatten a stored DoclingDocument (JSON) to plain text in reading order. Needed because Digitize refuses to
// re-process a PDF that is already in its library (e.g. the sample invoices ingested into the RAG library by
// step 07, 409 RESOURCE_LOCKED), and that stored copy is Docling JSON, not markdown.
function doclingToText(doc) {
  const lines = [];
  const walk = (node) => {
    for (const { $ref: ref } of node.children || []) {
      const [, kind, idx] = ref.split("/");
      const item = doc[kind]?.[+idx];
      if (!item) continue;
      if (kind === "texts" && item.text) lines.push(item.label === "section_header" ? `## ${item.text}` : item.text);
      else if (kind === "tables") {
        const rows = [];
        for (const c of item.data?.table_cells || []) (rows[c.start_row_offset_idx] ??= [])[c.start_col_offset_idx] = c.text;
        for (const r of rows) if (r) lines.push(`| ${Array.from(r, (x) => x ?? "").join(" | ")} |`);
      } else walk(item);
    }
  };
  walk(doc.body || {});
  return lines.join("\n");
}

async function storedText(base, name) {
  const list = await httpJson(`${base}/v1/documents?name=${encodeURIComponent(name)}`, { signal: AbortSignal.timeout(30_000) }, "Digitize lookup");
  const doc = (list.data || []).find((d) => d.name === name && d.status === "completed");
  if (!doc) return null;
  const c = await httpJson(`${base}/v1/documents/${doc.id}/content`, { signal: AbortSignal.timeout(30_000) }, "Digitize content");
  return typeof c.result === "string" ? c.result : doclingToText(c.result);
}

async function digitize(base, buf, name) {
  const form = new FormData();
  form.append("files", new Blob([buf], { type: "application/pdf" }), name);
  let jobId;
  try {
    ({ job_id: jobId } = await httpJson(`${base}/v1/jobs?operation=digitization&output_format=md&job_name=invoice-review`,
      { method: "POST", body: form, signal: AbortSignal.timeout(60_000) }, "Digitize upload"));
  } catch (e) {
    if (!/HTTP 409.*already been processed/.test(e.message)) throw e;
    const text = await storedText(base, name);
    if (!text?.trim()) throw e;
    return text;
  }
  try {
    const end = Date.now() + DIGITIZE_TIMEOUT_MS;
    for (;;) {
      const job = await httpJson(`${base}/v1/jobs/${jobId}`, { signal: AbortSignal.timeout(30_000) }, "Digitize status");
      if (job.status === "failed") throw new Error(`Digitize failed: ${str(job.error?.message || job.error)}`);
      if (job.status === "completed") {
        const d = job.documents?.[0];
        if (!d || d.status !== "completed") throw new Error(`Digitize: document ${d?.status || "missing"} ${str(d?.message)}`);
        const c = await httpJson(`${base}/v1/documents/${d.id}/content`, { signal: AbortSignal.timeout(30_000) }, "Digitize content");
        const text = typeof c.result === "string" ? c.result : JSON.stringify(c.result);
        if (!text.trim()) throw new Error("Digitize returned no text (scanned image without OCR?)");
        return text;
      }
      if (Date.now() > end) throw new Error("Digitize timed out");
      await sleep(2000);
    }
  } finally {
    // Digitize de-duplicates by file hash, so remove the job or the same PDF cannot be processed twice.
    fetch(`${base}/v1/jobs/${jobId}`, { method: "DELETE", headers: authHeader(base), signal: AbortSignal.timeout(30_000) }).catch(() => {});
  }
}

async function extract(base, text) {
  const j = await httpJson(`${base}/v1/extract`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text, json_schema: SCHEMA }),
    signal: AbortSignal.timeout(EXTRACT_TIMEOUT_MS),
  }, "Extract");
  return { data: j.data?.extraction ?? j.data, usage: j.usage || {} };
}

// Runs the whole chain. onStage("digitize" | "extract") lets the caller update the queue row.
async function runPipeline({ digitizeUrl, extractUrl, buf, name, onStage }) {
  const t0 = Date.now();
  onStage?.("digitize");
  const text = await digitize(digitizeUrl, buf, name);
  const t1 = Date.now();
  onStage?.("extract");
  const { data, usage } = await extract(extractUrl, text);
  const t2 = Date.now();
  return {
    fields: normalize(data),
    timings: {
      digitizeSeconds: +((t1 - t0) / 1000).toFixed(1),
      extractSeconds: +((t2 - t1) / 1000).toFixed(1),
      totalSeconds: +((t2 - t0) / 1000).toFixed(1),
      inputTokens: usage.input_tokens ?? null,
      outputTokens: usage.output_tokens ?? null,
    },
  };
}

module.exports = { runPipeline, normalize, SCHEMA };
