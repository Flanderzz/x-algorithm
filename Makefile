# =============================================================================
# AI Video Feed — developer Makefile
# =============================================================================
# Common tasks for local dev: bring up infra, (re)generate the test dataset,
# and seed Postgres + Redis + MinIO. Run `make` or `make help` for the menu.
#
# Container runtime defaults to podman-compose (see repo infra notes); override:
#   make infra-up COMPOSE="docker compose"
# =============================================================================

COMPOSE      ?= podman-compose
COMPOSE_FILE := infra/compose.yaml
VENV         := .venv
PY           := $(VENV)/bin/python
PIP          := $(VENV)/bin/pip

.DEFAULT_GOAL := help

# --- build -------------------------------------------------------------------
.PHONY: build fmt lint
build: ## cargo build the whole workspace
	cargo build

fmt: ## format Rust + check
	cargo fmt --all

lint: ## clippy
	cargo clippy --all-targets

# --- help --------------------------------------------------------------------
.PHONY: help
help: ## Show this help
	@echo "AI Video Feed — make targets:"
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

# --- infra -------------------------------------------------------------------
.PHONY: infra-up infra-down infra-wipe infra-ps
infra-up: ## Start Postgres + Redis + MinIO (detached)
	$(COMPOSE) -f $(COMPOSE_FILE) up -d

infra-ps: ## Show infra container status
	$(COMPOSE) -f $(COMPOSE_FILE) ps

infra-down: ## Stop infra (keeps data volumes)
	$(COMPOSE) -f $(COMPOSE_FILE) down

infra-wipe: ## Stop infra AND delete data volumes (destructive)
	$(COMPOSE) -f $(COMPOSE_FILE) down -v

# --- python env --------------------------------------------------------------
$(VENV)/.installed: scripts/requirements.txt
	python3 -m venv $(VENV)
	$(PIP) install -q --disable-pip-version-check -r scripts/requirements.txt
	@touch $@

.PHONY: venv
venv: $(VENV)/.installed ## Create .venv and install seed-loader deps

# --- dataset -----------------------------------------------------------------
.PHONY: dataset
dataset: ## Regenerate the deterministic test dataset (stdlib only)
	python3 datasets/generate.py

# --- seeding -----------------------------------------------------------------
.PHONY: seed seed-media reseed
seed: venv ## Load dataset into Postgres + Redis
	$(PY) scripts/seed_local.py

seed-media: venv ## Upload placeholder video objects to MinIO
	$(PY) scripts/seed_minio.py

reseed: venv ## Reset + reload every store (Postgres, Redis, MinIO)
	$(PY) scripts/seed_local.py --reset
	$(PY) scripts/seed_minio.py --reset

# --- one-shot ----------------------------------------------------------------
.PHONY: test-data
test-data: infra-up venv dataset ## Bring up infra + regen dataset + seed ALL stores (the "everything ready" target)
	$(PY) scripts/seed_local.py --reset
	$(PY) scripts/seed_minio.py --reset
	@echo ""
	@echo "test data ready: Postgres + Redis + MinIO seeded, golden feeds in datasets/expected_feeds.json"

# --- housekeeping ------------------------------------------------------------
.PHONY: clean
clean: ## Remove the virtualenv and Python caches
	rm -rf $(VENV)
	find . -type d -name __pycache__ -prune -exec rm -rf {} +
