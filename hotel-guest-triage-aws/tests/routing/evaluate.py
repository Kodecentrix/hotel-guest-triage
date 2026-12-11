"""Routing quality test: sends every labelled message to the deployed API
and checks where it was routed.

Usage:
    python tests/routing/evaluate.py --api-url https://abc123.execute-api.us-east-1.amazonaws.com

Positive class = "staff". The two numbers that matter:
  escalation recall      = staff messages correctly sent to staff / all staff messages
  false escalation rate  = faq messages wrongly sent to staff / all faq messages

Exits with code 1 if recall is below --min-recall, so CI can fail the pipeline.
"""

import argparse
import csv
import json
import sys
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

DEFAULT_CSV = Path(__file__).with_name("labelled-messages.csv")


def _request(method, url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode())


def run_one(api_url, row, timeout_s):
    sent = _request("POST", f"{api_url}/messages",
                    {"guest_name": "Test Guest", "room": "101", "message": row["message"]})
    request_id = sent["request_id"]
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        status = _request("GET", f"{api_url}/messages/{request_id}")
        if status["status"] != "queued":
            return row, status.get("route"), status.get("reply")
        time.sleep(1)
    return row, "timeout", None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--api-url", required=True)
    parser.add_argument("--csv", default=str(DEFAULT_CSV))
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--timeout", type=int, default=90)
    parser.add_argument("--min-recall", type=float, default=0.98)
    args = parser.parse_args()
    api_url = args.api_url.rstrip("/")

    with open(args.csv, newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))

    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        results = list(pool.map(lambda r: run_one(api_url, r, args.timeout), rows))

    tp = fn = fp = tn = timeouts = 0
    misroutes = []
    for row, route, _reply in results:
        expected = row["expected_route"].strip()
        if route == "timeout":
            timeouts += 1
            misroutes.append((row["id"], expected, "timeout", row["message"]))
            continue
        if expected == "staff":
            if route == "staff":
                tp += 1
            else:
                fn += 1
                misroutes.append((row["id"], expected, route, row["message"]))
        else:
            if route == "staff":
                fp += 1
                misroutes.append((row["id"], expected, route, row["message"]))
            else:
                tn += 1

    recall = tp / (tp + fn) if (tp + fn) else 0.0
    false_escalation = fp / (fp + tn) if (fp + tn) else 0.0

    print(f"Messages tested:        {len(results)}")
    print(f"Escalation recall:      {recall:.1%}  (target at least {args.min_recall:.0%})")
    print(f"False escalation rate:  {false_escalation:.1%}  (target under 10%)")
    print(f"Timeouts:               {timeouts}")
    if misroutes:
        print("\nMisroutes (id, expected, got, message):")
        for m in misroutes:
            print(f"  {m[0]:>4}  {m[1]:<6} {m[2]:<8} {m[3][:70]}")

    # A refund answered by the bot is the worst failure, so recall gates the build.
    if recall < args.min_recall or timeouts:
        sys.exit(1)


if __name__ == "__main__":
    main()
