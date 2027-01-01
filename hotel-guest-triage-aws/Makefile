# Everyday commands. Read each target before you run it: know what it does.
#   make test                         unit tests
#   make up                           run everything locally with docker compose
#   make up-frontend                  same, plus the guest frontend on http://localhost:8080
#   make push TAG=v1                  build arm64 image and push to ECR (first deploy, before CI exists)
#   make plan  ENV=dev TAG=v1         terraform plan for an environment
#   make apply ENV=dev TAG=v1         terraform apply for an environment
#   make destroy ENV=dev              tear an environment down
#   make smoke ENV=dev                smoke test the deployed API
#   make oci                          plan the Oracle Cloud stack
#   make monitor                      run the Ansible playbook on the Oracle VM

ENV        ?= dev
TAG        ?= $(shell git rev-parse --short HEAD 2>/dev/null)
REGION     ?= us-east-1
PROJECT    ?= hotel-triage
ACCOUNT_ID  = $(shell aws sts get-caller-identity --query Account --output text)
REGISTRY    = $(ACCOUNT_ID).dkr.ecr.$(REGION).amazonaws.com
IMAGE       = $(REGISTRY)/$(PROJECT)-app:$(TAG)
TF          = terraform -chdir=terraform/aws/live

.PHONY: test up up-frontend down push init plan apply destroy smoke oci monitor

test:
	pip install -q -r app/requirements-dev.txt
	pytest -q app/tests

up:
	docker compose up --build

up-frontend:
	docker compose -f docker-compose.yml -f frontend/compose.frontend.yml up --build

down:
	docker compose -f docker-compose.yml -f frontend/compose.frontend.yml down

push:
	aws ecr get-login-password --region $(REGION) | docker login --username AWS --password-stdin $(REGISTRY)
	docker buildx build --platform linux/arm64 --provenance=false -t $(IMAGE) --push app
	./scripts/ecr_scan_gate.sh $(PROJECT)-app $(TAG)

init:
	$(TF) init -reconfigure -backend-config=envs/$(ENV).backend.hcl

plan: init
	$(TF) plan -var-file=envs/common.tfvars -var-file=envs/$(ENV).tfvars -var=image_tag=$(TAG) -out=$(ENV).tfplan

apply:
	$(TF) apply $(ENV).tfplan

destroy: init
	$(TF) destroy -var-file=envs/common.tfvars -var-file=envs/$(ENV).tfvars -var=image_tag=destroy

smoke:
	./scripts/smoke_test.sh $$($(TF) output -raw api_url)

oci:
	terraform -chdir=terraform/oci init -backend-config=../aws/live/envs/dev.backend.hcl -backend-config=key=oci/terraform.tfstate
	terraform -chdir=terraform/oci plan -out=oci.tfplan

monitor:
	cd ansible && ansible-playbook playbook.yml --ask-vault-pass
