# Hotel Guest Triage System
## Local Development Environment Setup, Deployment and End-to-End Validation

**Date:** 15 December 2026  
**Project:** Hotel Guest Triage System  
**Environment:** WSL2 Ubuntu 24.04 LTS / VS Code  
**Execution mode:** Local development and testing

---

## 1. Overview

This document records the local development environment setup, application testing, Docker Compose deployment, troubleshooting, and end-to-end validation performed on 15 December 2026.

The objective was to establish a working local environment for the Hotel Guest Triage System, validate its application components, and test the guest-message processing workflow without provisioning or deploying additional AWS infrastructure.

All application and infrastructure testing described here was performed locally.

## 2. Development Environment

The project was developed using Windows Subsystem for Linux (WSL2), running Ubuntu 24.04 LTS, with Visual Studio Code connected to the WSL environment.

The following tools were available:

| Tool | Version |
|---|---|
| Python | 3.12.3 |
| Docker Engine | 29.8.0 |
| Docker Compose | 5.5.1 |
| GNU Make | 4.3 |
| Git | 2.43.0 |
| Terraform | 1.17.1 |
| AWS CLI | 2.36.5 |

Docker Engine was installed directly inside WSL2. Since the Docker service was initially stopped, it was started with:

```bash
sudo service docker start
```

Docker availability was confirmed using:

```bash
docker ps
```

## 3. Python Environment and Dependency Installation

A Python virtual environment was created in the application's directory:

```bash
cd app
python3 -m venv .venv
source .venv/bin/activate
```

Development dependencies were installed from:

```bash
pip install -r requirements-dev.txt
```

The installed dependencies included FastAPI, Uvicorn, Pydantic, Boto3, Pytest, and HTTPX.

## 4. Automated Test Execution

The application test suite was executed from the `app` directory:

```bash
pytest -v
```

**Result: 25 tests passed.**

The tests covered:

- AI functionality: 5 tests
- API functionality: 5 tests
- Failover functionality: 7 tests
- Worker functionality: 8 tests

One Starlette deprecation warning relating to HTTPX integration was observed. It did not prevent the tests from passing.

This established a successful baseline for the application's existing automated tests before running the containerised workflow.

## 5. Local Container Architecture

The project was started using Docker Compose from the project root.

The local environment included the following services:

| Service | Purpose | Local Port |
|---|---|---|
| API | Receives guest messages and exposes status endpoints | 8000 |
| DynamoDB Local | Local database service | 8001 |
| ElasticMQ | Local SQS-compatible message queue | 9324 |
| Worker | Processes queued guest messages | Internal |
| Init | Creates local database tables and queue | One-time initialization |

The environment used local AWS-compatible services rather than connecting to live AWS resources.

The services were defined in `docker-compose.yml`.

## 6. Troubleshooting: Shell Script Line Endings

During the first Docker Compose startup, the initialization container exited with code 2.

Inspection of the initialization logs revealed an error associated with the shell script:

```text
/init.sh: line 3: set: -
```

The issue was traced to Windows-style CRLF line endings in `local/init.sh`.

The line endings were converted to Unix LF format:

```bash
sed -i 's/\r$//' local/init.sh
```

The file format was verified using:

```bash
file local/init.sh
```

The script was then identified as a POSIX shell script without CRLF line endings.

Docker Compose was started again:

```bash
docker compose up --build -d
```

The second startup completed successfully. The initialization service exited successfully, while the API, worker, DynamoDB Local, and ElasticMQ services remained running.

This was an important troubleshooting exercise involving cross-platform line-ending compatibility between Windows-based editing environments and Linux containers.

## 7. Container Status Verification

The running services were checked using:

```bash
docker compose ps
```

The API, worker, DynamoDB Local, and ElasticMQ services were running.

The initialization container had completed its task successfully and exited as expected.

## 8. API Health Check

The API health endpoint was tested:

```bash
curl -i http://localhost:8000/health
```

**Result:** HTTP 200 OK.

This confirmed that the API service was running and responding to requests.

## 9. Guest Message Submission

A test guest message was submitted through the API:

```bash
curl -i -X POST http://localhost:8000/messages \
  -H "Content-Type: application/json" \
  -d '{"message":"What time is breakfast?"}'
```

**Result:** HTTP 202 Accepted.

The API returned a request identifier and confirmed that the message had been queued:

```json
{
  "request_id": "cc365a2f-f61a-4905-bd47-ffaacb6eece9",
  "status": "queued"
}
```

This confirmed that the API accepted the guest message and initiated the asynchronous processing workflow.

## 10. Worker Processing and AI Failover

The worker logs were inspected using:

```bash
docker compose logs --tail=100 worker
```

The logs showed that:

1. The worker received and picked up the queued guest message.
2. The worker attempted to use the configured primary Bedrock model.
3. The Bedrock request failed because a live Bedrock integration was not configured for this local test.
4. The application recorded an AI model failure.
5. The fallback and escalation logic was activated.
6. The request was routed to staff.

Relevant log events included:

```text
ai_model_failed
AIFallbacks: 1
Escalations: 1
message_done
route: staff
staff_alert_skipped_no_topic
```

The `staff_alert_skipped_no_topic` event indicated that no SNS topic ARN was configured in the local environment.

Therefore, the application demonstrated its staff-escalation path, but no actual SNS notification was delivered.

## 11. Guest Request Status Verification

The request status was retrieved using the request identifier returned by the API:

```bash
curl -i http://localhost:8000/messages/cc365a2f-f61a-4905-bd47-ffaacb6eece9
```

**Result:** HTTP 200 OK.

The response confirmed that the request had been escalated and routed to staff.

This completed the local test of the guest-message lifecycle:

1. Guest submits a message.
2. API accepts the message.
3. Message enters the queue.
4. Worker processes the message.
5. AI failure triggers fallback and escalation.
6. Request status becomes available through the API.

## 12. API Documentation Endpoint Observation

An attempt was made to inspect:

```text
/openapi.json
```

The expected OpenAPI paths were not available because the FastAPI application was configured with:

```python
docs_url=None
redoc_url=None
openapi_url=None
```

This was an intentional application configuration, not an API startup failure.

The application routes were inspected directly in `app/triage/api.py`.

The available endpoints included:

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/health` | Health check |
| POST | `/messages` | Submit a guest message |
| GET | `/messages/{request_id}` | Retrieve request status |

## 13. Git Change Review

The repository was reviewed to identify the local changes made during the exercise.

The working tree showed modifications to:

```text
local/init.sh
terraform/aws/live/envs/dev.tfvars
```

The `local/init.sh` modification addressed the CRLF-to-LF line-ending issue.

The existing `dev.tfvars` modification changed:

```hcl
create_budget = true
```

to:

```hcl
create_budget = false
```

This was intended to avoid creating a duplicate AWS Budget because a $5 monthly budget had already been created manually.

The changes were not treated as permission to deploy infrastructure. They must be reviewed before any commit or push.

## 14. Results Achieved

The following milestones were achieved:

- Established a working WSL2 Ubuntu development environment.
- Installed and verified the required development tools.
- Created and activated the Python virtual environment.
- Installed application development dependencies.
- Successfully executed all 25 automated tests.
- Built and started the local Docker Compose environment.
- Resolved a shell script line-ending issue.
- Successfully initialized DynamoDB Local and ElasticMQ.
- Verified API health with HTTP 200.
- Submitted a guest message and received HTTP 202.
- Confirmed asynchronous worker processing.
- Observed AI failure handling and staff escalation.
- Retrieved the final request status with HTTP 200.

## 15. Current Limitations and Next Steps

The work completed so far validates the local application workflow. It does not establish that all external cloud integrations are operational.

The following items remain outside the scope of this local validation:

- Live Amazon Bedrock inference.
- Actual Amazon SNS staff notifications.
- AWS infrastructure provisioning or deployment.
- Live AWS DynamoDB and SQS integration.
- Production deployment and end-to-end cloud validation.
- OCI integration validation.

These integrations will require separate configuration and testing when authorised.

**Cost-control note:** No Terraform apply or AWS infrastructure deployment was performed as part of this exercise. Local development remains the approach while maintaining the project's $5 AWS spending constraint.

## 16. Conclusion

The 15 December 2026 development session established a functional local environment for the Hotel Guest Triage System and successfully validated its core guest-message processing workflow.

Beyond passing the automated tests, the exercise demonstrated practical troubleshooting, container orchestration, asynchronous processing, API validation, worker monitoring, and application failover behaviour.

The local development milestone provides a foundation for further implementation and integration testing without requiring additional AWS expenditure.