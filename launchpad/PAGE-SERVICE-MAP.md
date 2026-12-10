# Page-to-service map: Carbon demo pages -> Launchpad services

Status: measured 2026-12-10 on the Session 9 VM (Launchpad v0.4.0 stack, Granite 4.0 Micro through Ollama, CPU only).
Evidence: `launchpad/tests/usecase-extract-check.js` (all 16 datasets through the stock Extract API; results in
`launchpad/tests/usecase-extract-results.json`), `usecase-extract-fixes.js`, `usecase-llm-check.js`.

## Finding

All six pages use ONE pattern: the user edits label + definition rows plus a block of free text, the page builds a prompt
(`messages.js`) and the LLM returns a flat JSON object (`label -> value`). That is exactly the stock Launchpad
**Extract** API (`POST /v1/extract {text, json_schema}` with one string property per label, `description` = the definition).
Only the judgement-heavy IT Ops tab needs more than Extract can give (see "Gaps").

## Map

Every page also has two static tabs ("Why IBM Power", "What We're Using") that need no service.

| Page | Tab | Service | Result |
|---|---|---|---|
| `entextract` | Book Review | Extract | 200 in 8 s, 4 of 4 fields filled |
| `entextract` | IT Ops Email (Italian + French scenarios) | LLM component, original prompt | Extract answered `Critical` for the Italian panic email, but the demo expects it NOT to follow sender panic (rule in `messages.js`: unavailable reporting tool = Medium). Original prompt through the LLM: `High` (closer; `business_impact` no longer mentions the sender's job). French email is `Critical` with both, which is right. See Gaps |
| `entextract` | Quote Email (logistics, calculated fields) | Extract, check the numbers | 200 in 47 s, 15 fields. Text fields fine; calculated fields (for example `calculated_pallet_height` "6 cm") look doubtful: compare with the scenario's expected values before showing |
| `piiextract` | Fraud Complaint | Extract | 200 in 13 s, all 8 PII fields exact |
| `piiextract` | Passport Verification | Extract on MRZ text (image upload gone with PassportEye) | First run HTTP 422 (`None is not of type 'string'` for absent fields). With `type: ["string","null"]` in the schema: 200 in 15 s |
| `piiextract` | Document Discovery | Extract | 200 in 17 s |
| `convintel` | 3 tabs | Extract | 200 in 50-70 s each. First two reviewed: summary, enum classifications (`Finance`, `Send Proposal`) and entities are sensible |
| `briefbuilder` | Product Launch, Event Campaign, Partner Enablement | Extract | 200 in 34-42 s each |
| `rfpassistant` | Opportunity Matching, Proposal Drafting, Exec Summary & Compliance | Extract | 200 in 50-54 s; the third took 276 s while the VM was overloaded (see Load) |
| `talentacquisition` | JD generation, Resume Search, Shortlist / Interview Pack | Extract | 200 in 30-42 s each |

Totals: 15 of 16 datasets worked first time; the 16th (passport) works with a nullable schema. Content quality was only
spot-checked, not scored.

## Gaps and how to close them

1. **No instruction field in Extract.** The request has only `text` plus one of `json_schema`, `json_example`, `schema_id`,
   `schema_name`. Rules that the pages put in their system prompt would have to go into the field `description`s. Test: adding
   the "Medium unless company-wide" rule to the `true_priority` description did NOT change the answer (still `Critical`).
   So: Extract for the extraction and generation tabs, the LLM component with the original prompt for the IT Ops tab.
2. **Nullable fields.** Build every schema with `type: ["string","null"]`, otherwise one absent field fails the whole call (HTTP 422).
3. **Italian email is `High`, not `Medium`, even with the original prompt.** Same prompt and temperature as the old demo,
   but Ollama instead of llama.cpp. Not investigated further.
4. **Passport image upload is gone.** PassportEye was dropped (Digitize has no image OCR in v0.4.0). The tab keeps working from
   MRZ text, which the page can pre-fill.

## Load (matters for a live demo)

Extract takes 8-70 s per call on this VM, and Ollama serves requests one at a time at full speed. During this run the load
average reached 68 and the embedding/reranker pods restarted (known CPU starvation, see JOURNEY Session 5b). Do not run two
tabs at once, and do not run ingestion while presenting.

## What this means for the build

No new backend service is needed: Extract and the `llm--ollama` component already cover every tab. What is missing is the
front end. The Carbon pages currently call llama.cpp through `llmClient.js` (port 3001 proxy). Two ways to get them onto Launchpad:

- **A. One custom service bundle ("use-case studio")**: the six Carbon pages in one image, its server calling Extract
  (and the LLM component for the IT Ops tab) server-side, deployed like `invoice-review`. Appears in the catalog.
- **B. Keep the existing Next.js app** and switch its pages to the `/launchpad/extract` adapter already in
  `carbon-ui/src/llama-proxy/server_final.js`. Smaller change, but it is not a catalog service.

Decision needed from the user.
