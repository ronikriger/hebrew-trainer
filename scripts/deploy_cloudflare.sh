#!/usr/bin/env bash
# Puts the phone web app online as a Cloudflare Worker (free plan), the same way as Lifeboard.
#
#   CLOUDFLARE_API_TOKEN=… scripts/deploy_cloudflare.sh
#
# The token needs Account › Workers Scripts › Edit. CLOUDFLARE_ACCOUNT_ID is optional: without it the
# script uses the token's first account. It prints the address: https://hebrew-trainer.<subdomain>.workers.dev
set -euo pipefail

NAME="${WORKER_NAME:-hebrew-trainer}"
API="https://api.cloudflare.com/client/v4"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AUTH="Authorization: Bearer ${CLOUDFLARE_API_TOKEN:?Set CLOUDFLARE_API_TOKEN (Workers Scripts: Edit)}"

ok() { python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d.get("success") else (print(d.get("errors"), file=sys.stderr) or 1))'; }

python3 "$ROOT/scripts/build_web.py"
python3 "$ROOT/scripts/build_worker.py"

ACCOUNT="${CLOUDFLARE_ACCOUNT_ID:-$(curl -fsS "$API/accounts" -H "$AUTH" | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"][0]["id"])')}"

echo "Uploading $NAME…"
curl -fsS -X PUT "$API/accounts/$ACCOUNT/workers/scripts/$NAME" -H "$AUTH" \
  -F 'metadata={"main_module":"worker.js","compatibility_date":"2025-11-01"};type=application/json' \
  -F "worker.js=@$ROOT/build/worker/worker.js;type=application/javascript+module" | ok

# Serve it on the account's workers.dev address (no preview addresses).
curl -fsS -X POST "$API/accounts/$ACCOUNT/workers/scripts/$NAME/subdomain" -H "$AUTH" \
  -H 'content-type: application/json' --data '{"enabled":true,"previews_enabled":false}' | ok

SUB="$(curl -fsS "$API/accounts/$ACCOUNT/workers/subdomain" -H "$AUTH" | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["subdomain"])')"
echo "Live at https://$NAME.$SUB.workers.dev/"
