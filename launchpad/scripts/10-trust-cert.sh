#!/bin/bash
# STEP 10 - export the catalog's Caddy root CA so browsers can TRUST the nip.io HTTPS routes (no more "unsafe" warnings).
# Idempotent. Run after step 04 (catalog up). Writes ~/caddy-local-root.crt (public certificate only, safe to share) and
# prints the one-line command that installs it on a Windows / macOS / Linux client.
#
# Why: Caddy signs every https://<service>-<slug>.<ip>.nip.io:8443 route with its own internal CA ("Caddy Local Authority").
# Browsers do not know that CA, so each route shows a certificate warning. Trusting this ONE root removes the warning for the
# catalog UI and every app on this VM (the root is regenerated on each fresh install, so this step is part of every install).
# Let's Encrypt is not an option: the VM is only reachable over the IBM VPN and public nip.io names are rate limited.
# Security: only trust the root on a machine you control (its private key lives on this VM). Remove it after the demo.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
step 10 "export Caddy root CA for browser trust"

OUT="${LP_ROOT_CERT_OUT:-$HOME/caddy-local-root.crt}"
CADDY="$(container_like 'caddy')"
[ -n "$CADDY" ] || die "no caddy container found - run 04-catalog.sh first"

fetch_root() { podman exec "$CADDY" cat /data/caddy/pki/authorities/local/root.crt > "$OUT.tmp" 2>/dev/null && grep -q 'BEGIN CERTIFICATE' "$OUT.tmp"; }

if ! fetch_root; then
  # the root is created when Caddy first issues a certificate: touch the catalog UI route to trigger it, then retry
  log "root CA not there yet - requesting the catalog UI once to make Caddy create it"
  curl -sk -o /dev/null --max-time 20 "https://catalog-ui.${PUBLIC_IP}.nip.io:${HTTPS_PORT}/" || true
  wait_for 90 "Caddy root CA file" fetch_root
fi
mv "$OUT.tmp" "$OUT"; chmod 644 "$OUT"

FP="$(openssl x509 -in "$OUT" -noout -fingerprint -sha256 | cut -d= -f2)"
log "root CA exported to $OUT"
log "SHA-256 fingerprint: $FP"
cat <<EOF

To remove the browser warnings, copy the file to your laptop and trust it (needs no admin rights on Windows):

  scp -i <key.pem> ${OS_USER}@<vm-fqdn>:caddy-local-root.crt .

  Windows (PowerShell):  Import-Certificate -FilePath .\\caddy-local-root.crt -CertStoreLocation Cert:\\CurrentUser\\Root
  macOS:                 sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain caddy-local-root.crt
  Linux (Chrome/NSS):    certutil -d sql:\$HOME/.pki/nssdb -A -t "C,," -n caddy-local-root -i caddy-local-root.crt

Then restart the browser. Check the fingerprint shown above matches the file you imported.
Remove after the demo: Windows certmgr.msc (Trusted Root Certification Authorities), macOS Keychain Access.
EOF
log "trust-cert step completed"
