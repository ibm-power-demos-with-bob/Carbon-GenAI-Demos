---
name: launchpad-power-cpu
title: "IBM Launchpad (AI Services) on IBM Power, CPU only - Granite via Ollama"
description: >
  Build the official IBM Launchpad / AI Services stack (catalog UI, Extract, Summarize, Digitize,
  RAG chat) on a fresh IBM Power10 RHEL VM with no GPU and no Spyre card. Granite 4.0 Micro is served by
  Ollama through a custom `ollama` LLM bundle. Everything runs on the VM, no cloud APIs.
  STATUS: VALIDATED - verified on a fresh TechZone reservation (RHEL 10.2 on Power10 CPU).
  Official Launchpad stack (Extract, Summarize, RAG/Digitize/Chat) + custom services (Invoice Review,
  6 Use-Case Pages) all healthy and tested end to end.
author: EMEA AI on IBM Power Squad
version: 0.2.0
repository: https://github.com/ibm-power-demos-with-bob/Carbon-GenAI-Demos
branch: feature/launchpad-power-cpu
tags:
  - ibm-power
  - launchpad
  - ai-services
  - granite
  - ollama
  - ppc64le
  - rhel
  - cpu-only
skills:
  - deploy-launchpad-power-cpu
techzone:
  platform_id: 6a7aba1916c56f06e4b1e910
  environment: AI-Ready RHEL on IBM Power On-Premises
  sizing: 8 vCPU / 50 GB RAM / >= 90 GB disk (RHEL 10.x)
  note: >
    Book the reservation MANUALLY (purpose Demo needs an ISC opportunity number: 4 days plus up to
    three 4-day extensions). The TechZone MCP is not relied on. Bob needs: FQDN, OS user, SSH key path.
---

# Launchpad on IBM Power (CPU only)

Plan and decisions: [RECIPE-PLAN.md](RECIPE-PLAN.md). Full history and findings: [JOURNEY.md](JOURNEY.md).
Known-good reference state to diff against: [reference/REFERENCE-STATE.md](reference/REFERENCE-STATE.md).
The Carbon + llama.cpp recipe on `main` ([../RECIPE.md](../RECIPE.md)) is separate and untouched.

## Quick start

1. **Reserve** (manual) the TechZone environment above. Note FQDN, OS user, key path. IBM VPN required.
2. **Launch** - tell Bob: *"Build Launchpad on IBM Power. Repo branch feature/launchpad-power-cpu, FQDN ..., user ..., key ..."*.
   Bob copies [remote-launch.sh](remote-launch.sh) to the VM and runs it; it clones the branch and starts
   `scripts/run-all.sh` under `nohup` (log: `~/launchpad-deploy.log`).
3. **Watch** the log; the run stops at the first failing step, fix the cause and resume with
   `bash ~/Carbon-GenAI-Demos/launchpad/scripts/run-all.sh <step>`.
4. **Trust the certificate** (once per install, avoids the browser's "unsafe" warning on every route): `run-all.sh` ends by
   exporting the Caddy root CA to `~/caddy-local-root.crt` on the VM and printing the client command. On Windows:
   `scp -i <key.pem> <user>@<fqdn>:caddy-local-root.crt .` then
   `Import-Certificate -FilePath .\caddy-local-root.crt -CertStoreLocation Cert:\CurrentUser\Root`, then restart the browser.
5. **Use** `https://catalog-ui.<public-ip>.nip.io:8443` (user `admin`, password in `~/.launchpad-admin-pw` on the VM).

## Steps

| Script | What it does |
|---|---|
| `scripts/01-host-prep.sh` | packages, linger, user podman socket, `sentient` group + limits, SELinux module (+ udica templates) |
| `scripts/02-build-cli.sh` | build `ai-services` CLI from tag v0.4.1 (+ vLLM reduced-scale patch, `LP_APPLY_VLLM_PATCH=0` to skip) |
| `scripts/03-ollama.sh` | Ollama container, `granite4.2:3b` (ChatML Modelfile, thinking off, `num_thread` 16), alias `ibm-granite/granite-4.2-3b`. 8B: `LP_OLLAMA_BASE_MODEL=granite4.2:8b LP_LLM_MODEL_ALIAS=ibm-granite/granite-4.2-8b` |
| `scripts/04-catalog.sh` | `catalog configure` (pty password wrapper), `catalog login`, register `ollama` bundle |
| `scripts/05-apps.sh` | create extract1 / summarize1 / rag1, start Stopped pods, healthcheck fix, wait healthy |
| `scripts/06-smoke-test.sh` | one call per service, PASS/FAIL table |
| `scripts/07-sample-data.sh` | (Optional sample data) ingest sample invoice PDFs into Digitize & OpenSearch vector store |
| `scripts/10-trust-cert.sh` | exports the Caddy "Local Authority" root CA to `~/caddy-local-root.crt` (public cert, prints SHA-256 + Windows/macOS/Linux trust commands) |
| `scripts/run-all.sh` | runs 01-06 and 10; 02-06 and 10 in a fresh `sudo -iu` session so new group/limits apply |

| `scripts/08-invoice-review.sh` | (Optional custom service) build `localhost/invoice-review:0.3.0`, register bundle, deploy `invoice-review1` chaining Digitize -> Extract |
| `scripts/09-usecase-pages.sh` | (Optional custom services) build shared Next.js image, register 6 use-case bundles, optionally deploy (`deploy <id>...`) |

## Key Learnings & Gotchas

- **Never run plain `ai-services bootstrap configure`** (reduces SMT 64 to 16, breaks CPU threads, SELinux and Spyre checks).
- **Always pass `--runtime podman --skip-validation power,spyre`** to CLI application commands.
- **CLI tables output to stderr**: The Launchpad CLI writes tabular outputs (`ps`, `info`, `bundle list`) to `stderr`; always capture with `2>&1`.
- **Route discovery**: `application info <app> --runtime podman` provides the exact `https://<service>-<slug>.<ip>.nip.io:8443` public URLs.
- **Template param prefixes**: When passing parameters during `application create --params`, keys must be prefixed with the template name (e.g. `invoice-review.invoice.digitize_url=...`).
- **Bundle updates require UUID**: `catalog bundle update <uuid> --file <tar>` requires the catalog bundle's UUID from `catalog bundle list`, not the catalog ID name.
- **Podman 6.1.1 healthcheck translation**: Podman 6.1.1 translates `httpGet` probes into failing bare `curl` commands and fails instantly on start-period. Fix with `podman update --health-cmd 'curl -f http://localhost:<port>/health || exit 1' --health-start-period 0s --health-retries 20 <container>`.
- **LiteLLM `/tokenize` shim**: The `llm--ollama` component bundle includes a local tokenizer shim on port 8001 so Launchpad services that call `/tokenize` start cleanly.
- **HTTPS warnings**: Caddy signs every nip.io route with its own internal CA, so browsers warn until that root is trusted. The root is regenerated on every fresh install (re-import it each time; remove the old one afterwards). Let's Encrypt cannot be used (VM only reachable over the IBM VPN, nip.io rate limits). Only trust the root on a machine you control: its private key lives on the VM.

## Rules that must never be broken

- Never run plain `ai-services bootstrap configure` (reduces SMT 64 to 16, SELinux and Spyre checks).
- Always `--runtime podman --skip-validation power,spyre`.
- No secrets in the repo; the admin password is generated on the VM (mode 600).
