#!/usr/bin/env bash
# Smoke test: the smallest end to end check that a deployment really works.
# Usage: scripts/smoke_test.sh <api-url>
#
# 1. /health answers 200
# 2. a message is accepted (202)
# 3. the worker processes it within 90 seconds (status leaves "queued")
set -euo pipefail

API="${1%/}"

echo "1/3 Health check: ${API}/health"
for i in $(seq 1 10); do
  if curl -fsS --max-time 5 "${API}/health" >/dev/null; then break; fi
  [ "$i" -eq 10 ] && { echo "Health check failed"; exit 1; }
  sleep 6
done

echo "2/3 Sending a test message"
REQUEST_ID=$(curl -fsS --max-time 10 -X POST "${API}/messages" \
  -H 'Content-Type: application/json' \
  -d '{"guest_name":"Smoke Test","room":"000","message":"What time is breakfast?"}' \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["request_id"])')
echo "   request_id=${REQUEST_ID}"

echo "3/3 Waiting for the worker"
for i in $(seq 1 30); do
  STATUS=$(curl -fsS --max-time 5 "${API}/messages/${REQUEST_ID}" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["status"])')
  if [ "$STATUS" != "queued" ]; then
    echo "Smoke test passed: status=${STATUS}"
    exit 0
  fi
  sleep 3
done

echo "Smoke test failed: message still queued after 90 seconds. Check the worker logs and the queue."
exit 1
