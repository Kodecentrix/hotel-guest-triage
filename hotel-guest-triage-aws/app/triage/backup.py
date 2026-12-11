"""Offsite backup: copies every staff ticket to Oracle Cloud Object Storage once a day.

Run with:  python -m triage.backup   (EventBridge Scheduler starts it as an ECS task)

Why another cloud? If the AWS account is compromised or locked, or someone deletes
the table, the hotel still has its ticket history somewhere the attacker cannot reach.

How it writes, and why it is safe:
  - BACKUP_PAR_URL is an Oracle "pre-authenticated request" that allows WRITING new
    objects only. It cannot list, read or delete. A leaked URL cannot destroy backups.
  - The Oracle bucket has a retention rule: objects cannot be deleted or changed for
    30 days, even by an Oracle admin. That is ransomware protection.
  - ECS injects the URL from AWS Secrets Manager at start. It is never in code or Terraform state.
"""

import datetime
import gzip
import json
import os
import sys
import urllib.request

import boto3

from triage import common

PAR_URL = os.environ.get("BACKUP_PAR_URL", "")

dynamodb = boto3.client("dynamodb")


def export_tickets():
    """Full scan of the tickets table as JSON lines. Fine for thousands of tickets;
    for millions you would use DynamoDB export to S3 instead.

    Items are kept in DynamoDB's typed format ({"S": ...}, {"N": ...}), so
    scripts/restore_tickets.py can put them back exactly as they were."""
    lines = []
    paginator = dynamodb.get_paginator("scan")
    for page in paginator.paginate(TableName=common.TICKETS_TABLE):
        for item in page.get("Items", []):
            lines.append(json.dumps(item))
    return lines


def upload(lines, now=None):
    now = now or datetime.datetime.now(datetime.timezone.utc)
    # New name every run: the retention rule forbids overwriting an existing object.
    object_name = f"tickets/{now:%Y/%m/%d}/tickets-{now:%Y%m%dT%H%M%SZ}.jsonl.gz"
    body = gzip.compress(("\n".join(lines) + "\n").encode("utf-8"))

    request = urllib.request.Request(
        PAR_URL.rstrip("/") + "/" + object_name,
        data=body,
        method="PUT",
        headers={"Content-Type": "application/gzip"},
    )
    with urllib.request.urlopen(request, timeout=60) as resp:
        if resp.status not in (200, 201):
            raise RuntimeError(f"unexpected status {resp.status}")
    return object_name, len(body)


def main():
    if not PAR_URL:
        common.log("backup_skipped_no_destination")
        return 1
    lines = export_tickets()
    object_name, size = upload(lines)
    common.emit("BackupSucceeded", 1)
    common.emit("BackupBytes", size, unit="Bytes")
    # Log the object name and counts only. Never the URL: it is a secret.
    common.log("backup_done", object=object_name, tickets=len(lines), bytes=size)
    return 0


if __name__ == "__main__":
    sys.exit(main())
