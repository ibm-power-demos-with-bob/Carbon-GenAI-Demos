# Fresh-instance acceptance test (Phase D)

First run of the Launchpad-on-Power10-CPU recipe on a brand-new reservation. Scripts were written blind (Session 8) and had never run on a VM.

## Environment
| Item | Value |
|---|---|
| Date | 2026-12-10 |
| TechZone request / environment | `6b1a7f8f097999e4ecbf0f16` / `6b1a7f930d836f2529e008ae` (purpose Demo, 4 days, ends 2026-12-14 10:35 UTC) |
| Platform | AI-Ready RHEL on IBM Power On-Premises (`6a7aba1916c56f06e4b1e910`), PowerVC image RHEL_10.2, Power10 dedicated, 8 vCPU (64 logical, SMT-8), ~48 GiB RAM |
| Host | `pvm1-mql4of9k.p688.pok-systems.techzone.ibm.com` (129.40.124.212), OS user `UR04Y79`, passwordless sudo, SELinux enforcing |
| Branch | `feature/launchpad-power-cpu` (VM clones from `ibm-power-demos-with-bob/Carbon-GenAI-Demos` on public GitHub) |
| Launch | `ssh -i <key> <user>@<fqdn> "bash -s" < launchpad/remote-launch.sh` (PowerShell: wrap in `cmd /c`) |

## Result: ALL 6 STEPS PASSED, invoice-review deployed and healthy

| Step | Start (VM clock) | Duration | Result |
|---|---|---|---|
| 1 host prep | 07:58:44 | ~1 min | OK first time |
| 2 build CLI v0.4.0 | 07:59:36 | ~1 min | OK first time (CLI reports `Version: unknown`, harmless; the `-X version.Version` ldflags guess does not bind) |
| 3 Ollama + granite4 | 08:00:14 | ~1 min | OK first time |
| 4 catalog + ollama bundle | 08:01:09 | ~2 min | OK first time |
| 5 apps (extract1, summarize1, rag1) | 08:03:17 | ~21 min | OK first time (rag1 is the slow one) |
| 6 smoke test | 08:24:03 | seconds | FAILED on host discovery (script bug), PASS after 3 fixes |

Steps 1-5 = ~25 min from `remote-launch.sh` to a running stack. Smoke test after fixes: ollama generate PASS, catalog api PASS, extract 5 s, summarize 8 s, digitize `GET /v1/jobs` PASS, chat `GET /db-status` PASS.

`08-invoice-review.sh` (run by hand, not part of `run-all.sh`): `podman build` of `localhost/invoice-review:0.2.0` on ppc64le **worked first time** (`npm ci` + `vite build` 5 s; image 730 MB), bundle registered, app `invoice-review1` created with `llm.ollama=true`, ready in ~3 min total. Verified from the PC over VPN: `/health` ok, `/api/info`, `/api/documents` (7 samples), UI `200 text/html`, `/api/hello` returned a Granite reply in 4.7 s (LLM injection and routing to LiteLLM/Ollama work). UI route and `imagePullPolicy: Never` with a `localhost/` image were accepted. The healthcheck `podman update` fix was not needed (container `healthy`). Browser check of the UI not done: self-signed cert (`ERR_CERT_AUTHORITY_INVALID`), accept it manually.

## Fixes made in the repo (all committed and pushed, re-run from the repo, no hand fixes on the VM)
1. **`find_host` (common.sh)**: `application list` does not exist in CLI v0.4.0. Now loops over apps from `application ps` and greps `application info <app>`. Route hosts are `<service>-<slug>.<ip>.nip.io:8443`.
2. **The CLI writes its tables (`ps`, `info`, `bundle list`) to STDERR**. Every `2>/dev/null` on those calls hid the output (also broke idempotence checks in 04, 05, 08). Now `2>&1`.
3. **Smoke test host names**: digitize API is `digitize-backend`, chat API is `chat-bot-backend` (guesses `digitize-api` / `chat-bot-api` were wrong).
4. **08**: UI host pattern is `invoice-review-<slug>` (not `invoice-review1-ui`).
5. **`catalog bundle update` takes the bundle UUID**, not the catalog ID (`bundle_uuid` helper in common.sh; used by 04 and 08). Update is rejected with 409 while an app runs from the bundle (documented, expected).

## Route names (per app, from `application info`)
- extract1: `extract-api-<slug>`; summarize1: `summarize-api-<slug>`
- rag1: `chat-bot-ui`, `chat-bot-backend`, `digitize-ui`, `digitize-backend`, `similarity-api` (each `-<slug>`)
- invoice-review1: `invoice-review-<slug>` (UI at `/`, API under `/api/*`)
- catalog: `catalog-ui.<ip>.nip.io:8443`, `catalog-api.<ip>.nip.io:8443`. Certificates are self-signed.

## Still unverified / next
- Full re-run of `run-all.sh` from step 1 on a clean VM with the final scripts (the fixes were only exercised on steps 4-6 and 8 re-runs).
- Visual check of the invoice-review UI in a browser (queue -> review -> export).
- 07 sample data not written; `RECIPE-LAUNCHPAD.md` and the Bob skill still say "unverified" in places; swap mock extraction for Digitize -> Extract.

---

# Run 2 (2026-12-11): upstream v0.4.1 + Granite 4.2 + thread cap

| Item | Value |
|---|---|
| TechZone request / environment | `6b1aecd0bd9bc48069b2c69d` / `6b1aecd5ddeca0cd6f6c4c82` ("Test v0.4 Launchpad", was due to end 2026-12-14 18:20 UTC; user extended it by 4 days on 2026-12-14, so about 2026-12-18 18:20 UTC; 2 extensions left) |
| Host | `pvm1-2f8qig9k.p1387.pok-systems.techzone.ibm.com` (129.40.98.211), user `U7J9N6M`, RHEL 10.2, 8 vCPU (64 logical), 48 GiB. Needs the IBM VPN. |
| Upstream | `IBM/project-ai-services` latest tag **v0.4.1** (vLLM patch applied cleanly) |

**Pass 1 (v0.4.1 + granite4 micro, defaults of the time):** steps 1-6 passed in 25 min, smoke test all PASS.
**Pass 2 (this branch, Granite 4.2 3B default):** apps deleted, `ollama rm` old alias, re-run from step 3: steps 3-6 passed in 14 min, smoke test all PASS (extract 4 s, summarize 3 s). 08 invoice-review and 09 use-case pages deployed; `/api/hello` 1.4 s. 07 sample data: 7/7 PDFs ingested (24 s each) after the fixes below; RAG chat answered from the ingested invoices in 17 s.

## Findings (all fixed in the repo)
1. **Ollama default threads are the biggest performance bug**: all 64 logical CPUs on 8 SMT-8 cores. Generation tok/s at `num_thread` 16 vs 64: granite4 micro 32 vs 0.7, granite4.2:3b 36 vs 9, granite4.2:8b 20 vs 7. 12-24 are all fine. Full 19-dataset Extract suite: **1203 s -> 395 s**, and the 233 s / 254 s outliers (EVENT_CAMPAIGN, LOGISTICS_QUOTE, a 413) disappear. `03-ollama.sh` now defaults `LP_OLLAMA_NUM_THREAD=16`.
2. **Granite 4.2 on Ollama v0.17.6 (ppc64le)** ships `TEMPLATE {{ .Prompt }}` (no chat format) and the model thinks by default. Through the Extract API that gave 422 (`Output is not valid JSON`) and 413 (reserved output tokens used up). Fix: `launchpad/ollama/granite4.2.Modelfile.tmpl` (ChatML, generation prompt ends with `<think></think>`, stop `<|im_end|>`, `num_thread`). `03-ollama.sh` uses it for any `granite4.2:*` base model.
3. **07 sample data on v0.4.1**: ingestion with `output_format=md` fails (`Invalid JSON ... txt_json or tab_json is None`, markdown parsed as JSON): use `json`. The status poll also compared a two-line string (`completed\ncompleted`, job + document) so every job waited the full timeout: now first match only, timeout `LP_INGEST_TIMEOUT` default 600 s. Failed documents stay in the library and make a re-run skip them: `DELETE /v1/documents/{id}` first.
4. **Embedding/reranker (vLLM CPU) restart loop, ROOT CAUSE found 2026-12-14** (460 restarts in 3.9 days, one every ~10 min, ~90 s down each time; earlier "flapping while CPU is busy" and "Ollama starvation" explanations were wrong; the ingestion `/tokenize` connection errors were these gaps). The scheduled podman healthcheck runs as a transient unit under the systemd USER MANAGER (`user@<uid>.service`), whose hard `nofile` was 524288; the vLLM pods request `nofile=134217728`, so `podman exec` (the healthcheck) fails in ~90 ms with `crun: setrlimit RLIMIT_NOFILE: Operation not permitted`, 20 failures in a row (20 x 30 s) trigger the `restart` action. A manual `podman healthcheck run` over SSH passes (the SSH session gets the high limit from `limits.conf`), only `systemd-run --user ... podman healthcheck run` reproduces it. The old drop-in `user-<uid>.slice.d/limits.conf` with `[Slice] LimitNOFILE=` is ignored by systemd. Fix (in `01-host-prep.sh`): `/etc/systemd/system/user@.service.d/limits.conf` (`[Service] LimitNOFILE=134217728`, `LimitMEMLOCK=infinity`) and a restart of `user@<uid>.service` while no containers run (step 1 does this). Applied on this VM 2026-12-14 (restart stops all containers: `podman pod start --all` + `podman start ollama-service` afterwards; one pod needed a second start); scheduled healthchecks then went 0/rc and `restarts` stayed 0. Check any VM with `systemctl show user@$(id -u).service -p LimitNOFILE` (must be 134217728) and `podman inspect <c> --format '{{.RestartCount}}'`.
5. **invoice-review: uploading a sample PDF failed with `HTTP 409 RESOURCE_LOCKED ... already been processed`** (2026-12-14): step 07 puts the same PDFs in the Digitize library and Digitize refuses to re-process a file it already holds. `pipeline.js` now catches that 409, looks the document up by name (`GET /v1/documents?name=`) and flattens its stored Docling JSON to text (`doclingToText`), so the sample PDFs can be uploaded for real (digitize 0.1 s, extract ~30 s, `F-26-0814` extracted correctly). Also the two seeded sample rows that showed "Extracting" (spinner) and "Pending" never changed and looked broken next to a real upload of the same file; all 7 sample rows are now "Awaiting review". The app was recreated on this VM (URL slug is now `140edd64da`; image tag stays `0.3.0`).
6. Chat returns "No documents found in the knowledge base" for terse questions (reranker scores 0.15-0.25 for invoice chunks, below its relevance cut-off) without calling the LLM; natural, table-oriented questions get an answer. Retrieval/rerank work, so not a model issue.

## Model comparison (full Extract suite, 19 datasets, `launchpad/tests/usecase-extract-check.js`, results in `launchpad/tests/usecase-extract-results.*.json`)
| Model (num_thread 16) | Total | HTTP 200 | Italian `true_priority` (must be Medium) | French (must be Critical) | Notes |
|---|---|---|---|---|---|
| granite4 micro (old default) | 395 s | 18/19 | Critical (wrong) | Critical | PASSPORT 422 |
| **granite4.2:3b (new default)** | 417 s | 18/19 | **Medium** | Critical | PASSPORT 413 |
| granite4.2:8b | 996 s | 18/19 | Medium | Critical | only model that passes PASSPORT; fails talent DEFAULTS (413); 40-90 s per call |
| granite4 micro, num_thread 64 (before) | 1203 s | 17/19 | Critical | Critical | |

Decision: 3B default (same speed as micro, follows the judgement rules). 8B is opt-in: `LP_OLLAMA_BASE_MODEL=granite4.2:8b LP_LLM_MODEL_ALIAS=ibm-granite/granite-4.2-8b` (the bundle lists both). Granite 4.2 30B (18+ GB) not tried: unusable on 8 cores. Direct-to-Ollama check with the raw template (wrong chat format) is in `launchpad/tests/model-compare.sh`.

## Still open
- Browser check of the invoice-review UI and the six use-case pages with the 3B model.
- A from-scratch run of `run-all.sh` (steps 1-6) with the final defaults; this VM went 1-6 on the old defaults, then 3-6 on the new ones.
- Ollama `num_ctx` is 4096 while the bundle advertises `maxModelLen` 32768 (long prompts are cut by Ollama, not rejected).
