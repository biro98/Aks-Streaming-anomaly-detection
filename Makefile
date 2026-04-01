.PHONY: help init lint test build train \
       tf-init tf-plan tf-apply tf-bootstrap-state \
       runner-bootstrap deploy-public deploy-private \
       kind-smoke-test docker-build docker-push

SHELL := /bin/bash
NETWORK_MODE ?= public
DOMAIN_MODE  ?= manufacturing
ENVIRONMENT  ?= dev
TF_DIR       := infra/terraform
TF_ENV_DIR   := $(TF_DIR)/envs/$(ENVIRONMENT)

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}'

# ─── Developer setup ───────────────────────────────────
init: ## Bootstrap local dev environment
	@echo "==> Installing Python dependencies with uv..."
	cd shared/python && uv sync
	cd services/event-generator && uv sync
	cd services/stream-consumer && uv sync
	cd services/anomaly-inference-api && uv sync
	cd services/alerting-service && uv sync
	@echo "==> Installing pre-commit hooks..."
	pre-commit install
	@echo "==> Done. Run 'make lint' / 'make test' to verify."

lint: ## Run ruff + mypy across all services
	uvx ruff check .
	uvx ruff format --check .
	uvx mypy shared/python --ignore-missing-imports
	@for svc in anomaly-inference-api stream-consumer alerting-service event-generator; do \
		echo "==> Mypy services/$$svc"; \
		uvx mypy services/$$svc --ignore-missing-imports; \
	done

test: ## Run pytest across all services
	@for svc in event-generator stream-consumer anomaly-inference-api alerting-service; do \
		if [ -d "services/$$svc/tests" ]; then \
			echo "==> Testing $$svc"; \
			(cd services/$$svc && python -m pytest tests -q --cov=. --cov-report=term-missing --cov-fail-under=70); \
		fi; \
	done

build: docker-build ## Alias for docker-build

# ─── Docker ────────────────────────────────────────────
SERVICES := event-generator stream-consumer anomaly-inference-api alerting-service dashboard
ACR_LOGIN_SERVER ?= $(shell grep ACR_LOGIN_SERVER .env 2>/dev/null | cut -d= -f2)

docker-build: ## Build all service images
	@for svc in $(SERVICES); do \
		echo "==> Building $$svc..."; \
		docker build --platform linux/amd64 --provenance=false -t aks-stream/$$svc:latest -f services/$$svc/Dockerfile .; \
	done

docker-push: ## Tag and push images to ACR
	@test -n "$(ACR_LOGIN_SERVER)" || { echo "Set ACR_LOGIN_SERVER"; exit 1; }
	@for svc in $(SERVICES); do \
		docker tag aks-stream/$$svc:latest $(ACR_LOGIN_SERVER)/$$svc:latest; \
		docker push $(ACR_LOGIN_SERVER)/$$svc:latest; \
	done

# ─── Training ──────────────────────────────────────────
train: ## Train anomaly detection models
	cd scripts && uv run python train_models.py --domain $(DOMAIN_MODE)

retrain-upload: ## Train + upload models to Azure Blob Storage
	cd scripts && uv run python train_models.py --domain $(DOMAIN_MODE) \
		--upload --storage-account $(shell terraform -chdir=$(TF_DIR) output -raw storage_account_name)

# ─── Terraform ─────────────────────────────────────────
tf-init: ## Terraform init with backend config
	cd $(TF_DIR) && terraform init -backend-config=../../backend.tfbackend

tf-plan: ## Terraform plan for the selected environment
	cd $(TF_DIR) && terraform plan \
		-var-file=$(TF_ENV_DIR)/terraform.tfvars \
		-var="network_mode=$(NETWORK_MODE)" \
		-var="domain_mode=$(DOMAIN_MODE)" \
		-out=tfplan

tf-apply: ## Terraform apply (requires tf-plan first)
	cd $(TF_DIR) && terraform apply tfplan

tf-bootstrap-state: ## Create TF state backend in Azure
	pwsh -File scripts/bootstrap.ps1

# ─── Runner ────────────────────────────────────────────
runner-bootstrap: ## Provision self-hosted GitHub runner VM
	pwsh -File runner/create-runner-vm.ps1

runner-stop: ## Deallocate runner VM
	pwsh -File runner/create-runner-vm.ps1 -Action stop

runner-start: ## Start deallocated runner VM
	pwsh -File runner/create-runner-vm.ps1 -Action start

# ─── Deployment ────────────────────────────────────────
deploy-public: ## Deploy stack in public mode
	NETWORK_MODE=public $(MAKE) tf-plan tf-apply _helm-deploy

deploy-private: ## Deploy stack in private mode
	NETWORK_MODE=private $(MAKE) tf-plan tf-apply _helm-deploy

_helm-deploy:
	$(eval TF_DIR_ABS := $(shell cd $(TF_DIR) && pwd))
	helm upgrade --install aks-stream k8s/base \
		-f k8s/values/values-$(NETWORK_MODE).yaml \
		-f k8s/values/values-$(DOMAIN_MODE).yaml \
		--set global.environment=$(ENVIRONMENT) \
		--set global.acrLoginServer=$(shell terraform -chdir=$(TF_DIR) output -raw acr_login_server) \
		--set global.imageTag=latest \
		--set eventGenerator.workloadIdentity.clientId=$(shell terraform -chdir=$(TF_DIR) output -json workload_identity_client_ids | jq -r '."event-generator"') \
		--set streamConsumer.workloadIdentity.clientId=$(shell terraform -chdir=$(TF_DIR) output -json workload_identity_client_ids | jq -r '."stream-consumer"') \
		--set anomalyInferenceApi.workloadIdentity.clientId=$(shell terraform -chdir=$(TF_DIR) output -json workload_identity_client_ids | jq -r '."anomaly-inference-api"') \
		--set alertingService.workloadIdentity.clientId=$(shell terraform -chdir=$(TF_DIR) output -json workload_identity_client_ids | jq -r '."alerting-service"') \
		--set streamConsumer.keda.eventHubNamespace=$(shell terraform -chdir=$(TF_DIR) output -raw eventhub_namespace) \
		--set streamConsumer.keda.checkpointStorageAccount=$(shell terraform -chdir=$(TF_DIR) output -raw storage_account_name) \
		--namespace aks-stream --create-namespace \
		--wait --timeout 10m

# ─── Local / Kind ──────────────────────────────────────
kind-smoke-test: ## Run a local Kind cluster smoke test
	@echo "==> Creating Kind cluster..."
	kind create cluster --name aks-stream-test 2>/dev/null || true
	@echo "==> Loading images..."
	@for svc in $(SERVICES); do \
		kind load docker-image aks-stream/$$svc:latest --name aks-stream-test 2>/dev/null || true; \
	done
	@echo "==> Deploying with Helm..."
	helm upgrade --install aks-stream k8s/base \
		-f k8s/values/values-public.yaml \
		-f k8s/values/values-$(DOMAIN_MODE).yaml \
		--set global.environment=local \
		--namespace aks-stream --create-namespace
	@echo "==> Smoke test complete. Run 'kind delete cluster --name aks-stream-test' to clean up."
