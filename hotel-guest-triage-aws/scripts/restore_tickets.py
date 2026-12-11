"""Restore drill: load a ticket backup from Oracle Cloud into a DynamoDB table.

1. Download a backup (needs your own OCI CLI login; the AWS side can only WRITE):
     oci os object list --bucket-name hotel-triage-ticket-backups --prefix tickets/
     oci os object get --bucket-name hotel-triage-ticket-backups \
       --name tickets/2026/12/08/tickets-20261208T010000Z.jsonl.gz --file backup.jsonl.gz
2. Restore into a NEW table first (never straight over production):
     python scripts/restore_tickets.py backup.jsonl.gz hotel-triage-dev-tickets-restore
3. Compare counts with the live table, then decide.

Time every step. "Restored N tickets in M minutes" is the number interviewers ask for.
"""

import gzip
import json
import sys
import time

import boto3


def main(path, table_name):
    dynamodb = boto3.client("dynamodb")
    started = time.time()

    with gzip.open(path, "rt", encoding="utf-8") as f:
        items = [json.loads(line) for line in f if line.strip()]

    # batch_write_item takes at most 25 items per call; resend anything DynamoDB returns as unprocessed.
    for i in range(0, len(items), 25):
        requests = [{"PutRequest": {"Item": item}} for item in items[i:i + 25]]
        while requests:
            resp = dynamodb.batch_write_item(RequestItems={table_name: requests})
            requests = resp.get("UnprocessedItems", {}).get(table_name, [])
            if requests:
                time.sleep(1)

    print(f"Restored {len(items)} tickets into {table_name} in {time.time() - started:.1f} seconds.")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: python scripts/restore_tickets.py <backup.jsonl.gz> <target-table>")
    main(sys.argv[1], sys.argv[2])
