/**
 * usecase-server.js - serves ONE Carbon demo page (env PAGE, e.g. "convintel") from the built carbon-ui app, and proxies the
 * pages' OpenAI-style chat call to the Launchpad LLM component injected by the catalog (env LLM_ENDPOINT, LLM_MODEL).
 *   GET  /            -> 302 /<PAGE>
 *   GET  /health      -> ok
 *   GET  /api/info    -> which page and which LLM
 *   POST /v1/chat/completions -> ${LLM_ENDPOINT}/v1/chat/completions with "model" replaced by LLM_MODEL
 *   everything else   -> Next.js (assets, the page itself)
 * The pages post model "gpt-3.5-turbo" (llama.cpp ignored it); the Launchpad LLM (LiteLLM -> Ollama) needs the real alias.
 */
const { createServer } = require("http");
const { parse } = require("url");
const next = require("next");

const PAGE = process.env.PAGE || "";
const PORT = parseInt(process.env.PORT || "8080", 10);
const LLM_ENDPOINT = (process.env.LLM_ENDPOINT || "").replace(/\/+$/, "");
const LLM_MODEL = process.env.LLM_MODEL || "";
const LLM_API_KEY = process.env.LLM_API_KEY || "";
const PAGES = ["entextract", "piiextract", "convintel", "briefbuilder", "rfpassistant", "talentacquisition"];
if (!PAGES.includes(PAGE)) { console.error(`PAGE must be one of ${PAGES.join(", ")} (got "${PAGE}")`); process.exit(1); }

const app = next({ dev: false });
const handle = app.getRequestHandler();

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => resolve(Buffer.concat(chunks)));
    req.on("error", reject);
  });
}
const send = (res, status, body, type = "application/json") => { res.writeHead(status, { "Content-Type": type }); res.end(typeof body === "string" ? body : JSON.stringify(body)); };

async function chat(req, res) {
  try {
    const body = JSON.parse((await readBody(req)).toString("utf8") || "{}");
    body.model = LLM_MODEL || body.model;
    body.stream = false;
    const r = await fetch(`${LLM_ENDPOINT}/v1/chat/completions`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...(LLM_API_KEY && { Authorization: `Bearer ${LLM_API_KEY}` }) },
      body: JSON.stringify(body), signal: AbortSignal.timeout(600_000),
    });
    send(res, r.status, await r.text());
  } catch (e) {
    send(res, 502, { error: { message: `LLM request failed: ${e.message || e}` } });
  }
}

app.prepare().then(() => {
  const server = createServer((req, res) => {
    res.on("error", () => {});                       // client went away mid-response (ECONNRESET / EPIPE)
    const { pathname } = parse(req.url);
    if (pathname === "/health") return send(res, 200, "ok", "text/plain");
    if (pathname === "/api/info") return send(res, 200, { page: PAGE, llmEndpoint: LLM_ENDPOINT, llmModel: LLM_MODEL });
    if (req.method === "POST" && pathname === "/v1/chat/completions") return chat(req, res);
    if (pathname === "/") { res.writeHead(302, { Location: `/${PAGE}` }); return res.end(); }
    handle(req, res, parse(req.url, true));
  });
  server.on("error", (e) => { console.error("[server]", e); process.exit(1); });
  process.on("uncaughtException", (e) => { if (e.code !== "ECONNRESET" && e.code !== "EPIPE") console.error("[uncaught]", e); });
  server.listen(PORT, "0.0.0.0", () => console.log(`usecase-page "${PAGE}" on :${PORT}, LLM ${LLM_ENDPOINT} (${LLM_MODEL})`));
});
