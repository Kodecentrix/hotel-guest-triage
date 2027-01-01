# Guest frontend: static files served by nginx, API calls forwarded to the api service.
# Runs as a non-root user on port 8080 (nginx-unprivileged image).
FROM nginxinc/nginx-unprivileged:1.27-alpine

# Where the API lives. Override at run time, e.g. -e API_UPSTREAM=http://api:8000
ENV API_UPSTREAM=http://api:8000

COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY site/ /usr/share/nginx/html/

# The base image already runs as the unprivileged nginx user (UID 101). Said explicitly
# so scanners and readers can see the container never runs as root.
USER 101

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/frontend-health || exit 1
