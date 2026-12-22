# Checkpoint — Carbon GenAI IBM Power Recipe

> **Branch `feature/launchpad-power-cpu`** — Launchpad V0.5.0 Migration & Environment Validation
> Last updated: 2026-12-22

---

## Status

**Launchpad v0.5.0 stack is up and healthy on the Power10 VM (rag1/extract1/summarize1, smoke test 6/6). The "containers not staying up" problem was `application create` failing on v0.5.0 (LiteLLM master key in the ollama bundle) — fixed and pushed. The shared recipe is NOT yet moved to v0.5.0: steps 07–09 and the invoice-review / use-case services still call the service APIs without the new bearer token.**

---

## What has been done

| Session | Key output |
|---|---|
| Jul 2026 | First end-to-end deployment validated on RHEL 9.4, p1279 environment (19m 14s) |
| Aug 2026 | v1 TechZone platform found disabled. RECIPE.md created. Barry doc started. |
| Aug 2026 | Full gap analysis vs. new Bob Recipe Template (published 2026-08-15). Recipe brief (`01-Carbon-GenAI-IBM-Power.md`) written — all 10 use cases, PROMPT #0–#3, demo script, sample inputs, known issues. All docs updated for v2 platform. |
| Sep 2026 | v2 TechZone platform (`6a7aba1916c56f06e4b1e910`) validated. RHEL 10.2 full deployment confirmed (38m 2s clean). All 4 services running. Granite 4.0 Micro LLM verified. Username handling fixed (`cecuser` → per-reservation). Barry doc updated. TechZone bug report drafted. Everything committed (`d639457`). |
| Sep 2026 (10th) | MCP reservation tested — confirmed `userVariables` bug (empty array → `TZ-FS5200_` image not found). Manual reservation works. Bug report updated with full API comparison evidence. `.carbonvenv` purged from all git history (175 commits, both remotes). `.gitattributes` added to prevent CRLF on shell scripts. New Farnell dual-deploy scripts added (`deploy-farnell-ui.sh`, `remote-launch-farnell.sh`). Both demos deployed and verified on `pvm1-sqqsd52k.p1210.pok-systems.techzone.ibm.com` (U3KAJZD, RHEL 10.2, reservation `6aa286be`, expires 2026-09-14). All 5 ports confirmed live. |
| Sep 2026 (10th, cont.) | All use case counts corrected to 18 across all docs. CE Marketplace PR opened: `github.ibm.com/ClientEngineering/bob/pull/231` — `Recipes/IBM-Power-GenAI/` with `README.md` and `01-IBM-Power-GenAI.md`. |
| Dec 2026 (21st) | **Launchpad V0.5.0 Upgrade & TechZone MCP Testing**: Tested `techzone-create-request` MCP tool; confirmed `userVariables` omission bug (empty array → `var.powervc_image_name` is `""` → Terraform `Invalid index` at `main.tf:204`). Connected to active manual reservation `6b1aecd0bd9bc48069b2c69d` (`pvm1-2f8qig9k.p1387.pok-systems.techzone.ibm.com`, valid until 2026-12-22T18:20Z). Built Launchpad V0.5.0 CLI on `ppc64le`. Adapted custom `ollama-llm` bundle for V0.5.0 Model Manager (`models.yaml`, `profiles.yaml`, LiteLLM master key env). Cleanly configured V0.5.0 catalog, LiteLLM gateway, and Caddy ingress. Updated all deployment scripts in `launchpad/scripts/` and pushed to `feature/launchpad-power-cpu`. |
| Dec 2026 (22nd) | **v0.5.0 fix + wrap-up**: diagnosed on `pvm1-2f8qig9k` (host healthy: linger on, 0 restarts, no OOM). Root cause: model-pod LiteLLM had `LITELLM_MASTER_KEY`, so the CLI's `/health` probe (`fake-api-key`) got `400 No connected db` and the service pods (extract-api, chat-bot, digitize…) were never created. Removed the key (commit `67a91ae7`), deleted the half-deployed apps and orphaned models, re-ran 04/05: all apps healthy. v0.5.0 service APIs need `catalog service-token`; `06-smoke-test.sh` updated, 6/6 PASS. Details: `launchpad/JOURNEY.md` "Session 13". |

---

## Key files

| File | Purpose |
|---|---|
| [`01-Carbon-GenAI-IBM-Power.md`](01-Carbon-GenAI-IBM-Power.md) | **The recipe brief** — this is what gets submitted to the CE Marketplace (along with `RECIPE-README.md`) |
| [`RECIPE-README.md`](RECIPE-README.md) | One-paragraph marketplace blurb |
| [`RECIPE-CONTEXT-FOR-BARRY.md`](RECIPE-CONTEXT-FOR-BARRY.md) | Management summary — passed to Barry, forwarded to Florian (deleted in the working tree, not yet committed) |
| [`TECHZONE-BUG-REPORT.md`](TECHZONE-BUG-REPORT.md) | Draft email to `techzone.help@ibm.com` — MCP `userVariables` bug, ready to send (deleted in the working tree, not yet committed) |
| [`RHEL10-COMPATIBILITY.md`](RHEL10-COMPATIBILITY.md) | Analysis notes from RHEL 9→10 migration (historical reference) |
| [`RECIPE-JOURNEY.md`](RECIPE-JOURNEY.md) | Full development log — do not rewrite, only append |
| [`deployment/deploy-carbon-genai.sh`](deployment/deploy-carbon-genai.sh) | The deploy script — RHEL version detection for Node.js, LF line endings, validated on RHEL 10.2 |
| [`deployment/deploy-farnell-ui.sh`](deployment/deploy-farnell-ui.sh) | Deploys Farnell-tailored UI on port 3002, reusing shared llama-server |
| [`deployment/remote-launch-farnell.sh`](deployment/remote-launch-farnell.sh) | Remote launcher for Farnell UI deploy |
| [`.bob/skills/deploy-carbon-genai-power.md`](.bob/skills/deploy-carbon-genai-power.md) | Bob skill — v2 platform, per-reservation username, 10 use cases |
| [`launchpad/JOURNEY.md`](launchpad/JOURNEY.md) | Launchpad work log — read the last checkpoint ("Session 13") |

---

## TechZone reference

| Item | Value |
|---|---|
| Platform ID | `6a7aba1916c56f06e4b1e910` |
| Platform name | AI-Ready RHEL on IBM Power On-Premises |
| Collection ID | `6261d3584670d7001e3d483a` |
| Provisioner | `base-onpremise-powervc-vm` (v2) |
| Default image | RHEL 10.2 |
| Launchpad test VM | `pvm1-2f8qig9k.p1387.pok-systems.techzone.ibm.com`, user `U7J9N6M`, key `techzone-power-key-u7j9n6m.pem` (repo root), reservation `6b1aecd0bd9bc48069b2c69d`, ends 2026-12-22 ~18:20 UTC |
| Last Carbon-UI test environment | `pvm1-sqqsd52k.p1210.pok-systems.techzone.ibm.com` (U3KAJZD, expired 2026-09-14) |
| SSH key | `C:\Users\029878866\Downloads\techzone-power-key.pem` |
| MCP bug report | `6a9ab558f920404955f890a1`, `6a9ab864c1a0571dc9285fd4`, `6aa2810c2304c2cc2ef9ce6d`, `6aa284ee4220415df51ab728` — `userVariables` not passed |

---

## Next steps

**Launchpad (current work, branch `feature/launchpad-power-cpu`)**

1. v0.5.0 service-API auth (analysis done 2026-12-22, see JOURNEY "Session 13b"): the six use-case pages only call the LLM pod, so they should need NO change (just verify). `07-sample-data.sh` is a host script: add `tok digitize` (move `tok()` from `06-smoke-test.sh` into `common.sh`). The invoice-review service (server-side Digitize + Extract calls) needs a token approach: recommended = host-side refresher that logs in with `~/.launchpad-admin-pw`, writes `digitize` + `extract` tokens to a file mounted into the pod (re-minted every ~30 min), `pipeline.js` reads the file per request; fallback = deploy invoice-review in its existing mock mode (leave `DIGITIZE_URL`/`EXTRACT_URL` unset). Not possible: `# @credential:service` is rejected for bundles (HTTP 422); a browser PKCE login for a custom UI (the redirect must be a built-in service's registered UI; the service list is fixed); token TTL is capped at 1 h and `catalog configure` has no TTL flags. The refresher is demo-grade (admin identity). Alternative worth costing: customise the OFFICIAL Digitize UI (open source) so invoice-review runs as the `digitize` service UI and uses the sanctioned login. See JOURNEY "Session 13b" correction.
2. Clean `launchpad/scripts/run-all.sh` on a fresh reservation (the old one ends 2026-12-22 ~18:20 UTC); check pods stay at 0 restarts, browser-check the six use-case pages.
3. Refresh `launchpad/RECIPE-LAUNCHPAD.md` (still says v0.4.1) and `.bob/skills/deploy-launchpad-power-cpu.md` (add: no LiteLLM master key in the ollama bundle, service tokens, recovery steps), then move the shared recipe from v0.4.1 to v0.5.0.
4. The working tree has uncommitted changes from before this session (carbon-ui pages, `.bob/skills/deploy-launchpad-power-cpu.md`, deleted `RECIPE-CONTEXT-FOR-BARRY.md` / `TECHZONE-BUG-REPORT.md` and `.ipynb_checkpoints` files, untracked `deployment/*-rar-*.sh`, `caddy-local-root.crt`): review and commit or discard.

**Older items (Sep/Oct, probably stale — check `git branch` for `denmark-2026`)**

1. **Before Thursday** — deploy is running on the Denmark VM. Once complete (~38 min from start),
   push the Danish-tailored files and rebuild. You are currently on the `denmark-2026` local branch.
   Run these scp commands from the repo root:
   ```
   KEY="C:\Users\029878866\Downloads\techzone-power-key-denmark.pem"
   HOST="UY32QEF@pvm1-fso8l13k.p651.pok-systems.techzone.ibm.com"
   BASE="carbon-ui/src/app"
   scp -i "$KEY" $BASE/entextract/defaults.js         "$HOST:~/Carbon-GenAI-Demos/$BASE/entextract/defaults.js"
   scp -i "$KEY" $BASE/entextract/it-ops-emails.js    "$HOST:~/Carbon-GenAI-Demos/$BASE/entextract/it-ops-emails.js"
   scp -i "$KEY" $BASE/entextract/logistics-quote.js  "$HOST:~/Carbon-GenAI-Demos/$BASE/entextract/logistics-quote.js"
   scp -i "$KEY" $BASE/convintel/defaults.js           "$HOST:~/Carbon-GenAI-Demos/$BASE/convintel/defaults.js"
   scp -i "$KEY" $BASE/home/page.js                    "$HOST:~/Carbon-GenAI-Demos/$BASE/home/page.js"
   ssh -i "$KEY" "$HOST" "cd ~/Carbon-GenAI-Demos/carbon-ui && yarn build && pm2 restart nextjs-app"
   ```
   Demo at: `http://pvm1-fso8l13k.p651.pok-systems.techzone.ibm.com:3000` (IBM VPN required)

2. **After Thursday** — return local working copy to the generic demo:
   ```
   git checkout main
   ```
   The `denmark-2026` branch is preserved locally. See [`TAILORING.md`](TAILORING.md) for the full pattern.

3. **CE Marketplace PR** — awaiting review: `github.ibm.com/ClientEngineering/bob/pull/231`

4. **Send TechZone bug report** (optional / when time allows) — copy [`TECHZONE-BUG-REPORT.md`](TECHZONE-BUG-REPORT.md) to `techzone.help@ibm.com`

---

## Branch state

| Branch | State | Purpose |
|---|---|---|
| `main` | Clean, in sync with GitHub | Generic reusable demo |
| `denmark-2026` | Local only, never push | Danish tailoring for Thursday session |
| `feature/launchpad-power-cpu` | Pushed (latest: v0.5.0 bundle fix + smoke-test tokens + checkpoint) | Launchpad on Power CPU recipe |

---

## Starting a new task

Paste this into the first message:

```
Continue the Launchpad on IBM Power (CPU-only) work on branch feature/launchpad-power-cpu in
c:\BobWorkSpace\Carbon-GenAI-Demos. Read _checkpoint.md and the end of launchpad/JOURNEY.md
("CHECKPOINT (2026-12-22, Session 13)"). The v0.5.0 application-create failure is fixed. Next: make steps
07/08/09 and the invoice-review / use-case services use v0.5.0 service tokens, do a clean run-all.sh on a
fresh reservation, refresh RECIPE-LAUNCHPAD.md + the Bob skill, then move the shared recipe from v0.4.1 to
v0.5.0. IBM VPN required. CE Marketplace PR (Recipes/IBM-Power-GenAI) is at
github.ibm.com/ClientEngineering/bob/pull/231.
```
