# Guest frontend

A web app for hotel guests to send a request, follow its progress and read the reply.
It sits in front of the existing API and needs **no change to any existing code**.

## What guests can do

- Send a request with their name, room and message (the same limits as the API: 80, 10 and 1,000 characters).
- Start from a common question (breakfast, Wi-Fi, check out, pool, parking, shuttle, room service).
- Watch the request move through three steps: sent, being read, then answered or passed to the front desk.
- Read the reply, and copy the request code to quote at the front desk.
- Reopen earlier requests from the same device. The list is kept in the browser only (last 10, a short preview of each message).
- See whether the assistant is reachable, with the front desk number if it isn't.

## How it works

```
Browser ──> frontend (nginx, port 8080) ──┬─ /, *.css, *.js     static files in site/
                                          ├─ GET  /health        ─┐
                                          ├─ POST /messages      ─┼─> api service (existing, unchanged)
                                          └─ GET  /messages/{id} ─┘
```

The browser only ever talks to the frontend, so every call is same origin. That is why the API needs
no CORS settings. nginx forwards exactly the three API routes and nothing else.

| Path | Purpose |
| --- | --- |
| `site/index.html`, `site/styles.css`, `site/app.js` | The guest app. Plain HTML, CSS and JavaScript, no build step |
| `nginx/default.conf.template` | Serves the site and forwards the API routes to `${API_UPSTREAM}` |
| `Dockerfile` | `nginx-unprivileged` image: runs as a non-root user on port 8080 |
| `compose.frontend.yml` | Adds the frontend to the existing local stack without editing `docker-compose.yml` |

## Run it locally

From the project folder (`hotel-guest-triage-aws/`):

```bash
make up-frontend
```

That runs `docker compose -f docker-compose.yml -f frontend/compose.frontend.yml up --build`.
`make down` stops everything, frontend included.

Open http://localhost:8080.

Locally there is no Bedrock, so every request ends with "Passed to the front desk". That is the
worker failing safe, as described in the main README. On AWS, common questions come back answered.

## Build the image on its own

```bash
docker build -t hotel-triage-frontend ./frontend
docker run --rm -p 8080:8080 -e API_UPSTREAM=http://<api-host>:8000 hotel-triage-frontend
```

`API_UPSTREAM` is where the API lives. It defaults to `http://api:8000`, the service name in Compose.

## Security

- **Only three API routes are exposed,** each limited to its own method (`GET /health`, `POST /messages`, `GET /messages/{id}` with a UUID). Anything else returns 403 or 404.
- **Rate limit on new requests:** 10 a minute per IP address, with a burst of 5. Over the limit, nginx returns 429 and the page tells the guest to wait or dial 9.
- **Body size capped at 8 KB,** well above a 1,000 character message.
- **Headers:** a strict Content Security Policy (everything from the same origin, no inline scripts or styles), `frame-ancestors 'none'` against clickjacking, `nosniff`, `no-referrer`, and no nginx version in responses.
- **No HTML injection:** everything a guest types, and every reply from the API, is put on the page as text, never as HTML.
- **Non-root container** on an unprivileged port.
- **Less personal data on the device:** the browser history keeps only an 80 character preview of each message.

## Deploying to AWS

This folder does not change the Terraform. When the team is ready, there are two common options:

1. **Another ECS service** running this image behind the same ALB, with `API_UPSTREAM` set to the API's
   internal address, and a listener rule sending `/` to the frontend target group.
2. **S3 and CloudFront** for the files in `site/`, with a CloudFront behaviour that forwards `/messages*`
   and `/health` to the ALB. This keeps the same origin rule without nginx.

Either option needs new Terraform in `terraform/aws/modules/`, reviewed like any other infrastructure change.

## Note on the existing page

The API already serves a simple form at `/` from `app/triage/static/index.html`. This frontend does not
replace or touch it. Both work side by side: the API's page on port 8000, this app on port 8080.
