# AI Guest Request Triage: a multi cloud DevOps project (AWS and Oracle Cloud)

A containerised service that triages hotel guest messages during busy check-in. FAQs are answered by AI. Refunds, booking changes, complaints and special requests go to staff as structured tickets. Releases flow through a full CI/CD pipeline with blue/green deployments and automatic rollback.

Each cloud has **one job, chosen for a reason**:

| Cloud | Job | Why this cloud |
| --- | --- | --- |
| **AWS** | Primary runtime: ECS Fargate, ALB, SQS, DynamoDB, Bedrock, CI/CD target | Everything that must be fast and close together lives in one region |
| **Oracle Cloud** | Offsite backups (Object Storage with a retention lock), outside-in monitoring (Prometheus, Grafana) and an image mirror (OCI Container Registry) | Backups an AWS attacker cannot delete, a monitor that still works when AWS is the thing that is down, and images that are not locked to one registry. Designed to fit the Always Free tier |

AI resilience stays inside AWS: if the primary Bedrock model is throttled, the worker switches to a backup Bedrock model with its own quota, and if both fail, the message goes to staff.

GitHub reaches AWS with OIDC (no stored AWS keys). AWS writes to Oracle through a write only, expiring URL kept in Secrets Manager. The one long lived secret is the OCIR auth token for the optional image mirror, owned by a push only user.

> Status: build in progress. Replace this line with your results table after the load tests.

## Architecture

```
                         AWS (primary)
Guest -> WAF -> ALB -> API service (ECS) -> SQS -> Worker service (ECS) -> Bedrock primary model (+ Guardrail)
                          |                           |-> Bedrock backup model when the primary fails
                          +-> DynamoDB <--------------+-> SNS -> staff
                                 |
               nightly ECS task  +--(write only URL)--> Oracle Object Storage (30 day retention lock)

Oracle VM (Prometheus + blackbox + Grafana) --probes /health every 30 s--> ALB
GitHub Actions --OIDC--> AWS (deploy)  and  --auth token--> OCI Container Registry (image mirror)
```

## The pipeline

```
Pull request -> CI: unit tests, arm64 image build, terraform validate (AWS, OCI),
                    ansible-lint, Checkov, terraform plan (dev + prod, read only role)
Merge to main -> CD: build once -> push to ECR (+ OCI Container Registry) -> scan gate
                    -> apply dev -> smoke test -> routing accuracy gate
                    -> manual approval -> apply prod (blue/green) -> smoke test
```

## Repo layout

```
app/                      Python service: api.py, worker.py, ai.py, backup.py + tests
bootstrap/                AWS account setup: state bucket, ECR, permissions boundary, GitHub OIDC roles
terraform/aws/modules/    security, network, messaging, data, ai, ecs, monitoring
terraform/aws/live/       AWS root module + envs/common.tfvars, dev.tfvars, prod.tfvars
terraform/oci/            backup bucket + write only URL, container registry, monitoring VM and network
ansible/                  configures the Oracle VM: hardening, Docker, Prometheus, Grafana
../.github/workflows/     ci.yml, deploy.yml, teardown.yml (at the repository ROOT: GitHub only reads workflows there)
scripts/                  ecr_scan_gate.sh, smoke_test.sh, restore_tickets.py
staff/staff_cli.py        front desk ticket tool
frontend/                 guest web app (nginx + static site), forwards only the three API routes
tests/routing, tests/load quality gate and k6 load profiles
docker-compose.yml        local stack (no cloud needed)
Makefile                  everyday commands
```

## Build order

Do these in order. Each step works on its own, so you always have something running.

1. **Local:** `make test`, then `make up`. Add the guest web app with `make up-frontend` and open http://localhost:8080 (see frontend/README.md).
2. **AWS bootstrap:** `cd bootstrap && terraform apply -var github_repository=OWNER/REPO` (required: there is no default, so the pipeline roles only ever trust your own repo)
3. **AWS dev by hand:** `make push TAG=v1`, `make plan ENV=dev TAG=v1`, `make apply ENV=dev`
4. **Pipeline:** add the GitHub variables below, create the `dev` and `production` environments, open a pull request.
5. **Oracle Cloud:** `oci setup config`, fill `terraform/oci/terraform.tfvars`, `make oci`, apply.
6. **Connect the backup:**
   ```bash
   aws secretsmanager put-secret-value \
     --secret-id "$(terraform -chdir=terraform/aws/live output -raw backup_secret_name)" \
     --secret-string "$(terraform -chdir=terraform/oci output -raw backup_par_url)"
   ```
   Then set `enable_offsite_backup = true` in the env tfvars and deploy.
7. **Oracle monitoring:** copy `ansible/inventory.ini.example` and `ansible/group_vars/monitor/vars.yml.example`, create the vault, then `make monitor`. Open the `grafana_url` output.

8. **Image mirror (optional):** in the OCI console, create a user `ci-image-pusher` and a group `ci-image-pushers`, add the user to the group, and add this policy in the root compartment:
   ```
   Allow group ci-image-pushers to manage repos in compartment hotel-triage
   ```
   Generate an auth token for that user. Add it to GitHub as the secret `OCIR_AUTH_TOKEN`, and the username (`<namespace>/ci-image-pusher`) as `OCIR_USERNAME`.

### GitHub repository variables

| Variable | Value |
| --- | --- |
| AWS_REGION | us-east-1 |
| TF_STATE_BUCKET | bootstrap output `state_bucket_name` |
| ECR_REPOSITORY | bootstrap output `ecr_repository_name` |
| AWS_PLAN_ROLE_ARN | bootstrap output `github_plan_role_arn` |
| AWS_DEPLOY_ROLE_ARN | bootstrap output `github_deploy_role_arn` |
| STAFF_EMAIL / ALARM_EMAIL | your email |
| OCIR_REGISTRY | oci output `ocir_registry` (optional, step 8) |
| OCIR_REPOSITORY | oci output `ocir_repository` |

GitHub secrets (step 8 only): `OCIR_USERNAME`, `OCIR_AUTH_TOKEN`.

## Security model across clouds

| Connection | How it authenticates | What a leak would allow |
| --- | --- | --- |
| GitHub to AWS | OIDC, role trusted only for the `dev` and `production` environments | Short lived; boundary caps any role it creates |
| GitHub to OCI Container Registry | Auth token of a push only user, stored as a GitHub secret | Push or overwrite tags in one compartment's repositories (tags are immutable, so overwrite fails). Rotate it regularly |
| AWS to Oracle | Write only pre-authenticated URL in Secrets Manager, with an expiry date | Add files to the backup bucket. Cannot read, list, overwrite or delete |
| You to Oracle VM | SSH key from your IP only; Grafana from your IP only | Nothing from the rest of the internet |

Guest messages never leave AWS for AI processing. The backup model is also Bedrock and uses the same Guardrail, and a message the Guardrail blocks is never retried.

## Cost

AWS Fargate, the ALB and (in prod) NAT and WAF bill every hour they exist. The Oracle side is designed to fit the Always Free tier, but Oracle changed those limits in 2026, so check the current ones before you raise the VM size. Destroy AWS environments when you are not using them.

## SLOs and results

| Indicator | Target |
| --- | --- |
| p95 time to first response | under 5 s at peak |
| Escalation recall | at least 98% (gates every release) |
| Lost messages | 0 |
| Guests unanswered when the primary model is throttled | 0 (backup model, then staff) |
| Hours since last offsite backup | under 26 |

| Test | p95 response | Recall | Notes |
| --- | --- | --- | --- |
| Baseline | | | |
| Spike 10x (before and after fix) | | | |
| Primary model failure drill (failover to backup model) | | | |
| Bad release (rollback drill) | | | |
| Restore drill (from Oracle backup) | | | |
