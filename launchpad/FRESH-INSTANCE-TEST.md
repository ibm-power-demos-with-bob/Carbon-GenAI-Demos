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
