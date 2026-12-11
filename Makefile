.PHONY: help setup ts-ip networking-up networking-down coredns-restart ci_cd-up ci_cd-down all-up all-down

NETWORK  := homelab-proxy
NET_ENV  := --env-file ./networking/.env -f ./networking/docker-compose.yaml
CICD_ENV := --env-file ./ci_cd/.env -f ./ci_cd/docker-compose.yaml
SUDO     := $(if $(filter 0,$(shell id -u)),,sudo)

help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

setup: ## Copy .example configs (never overwrites) and stop the host from using Tailnet DNS
	@docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is required"; exit 1; }
	@for f in networking/.env networking/coredns/Corefile ci_cd/.env ci_cd/komodo/config/core.config.toml; do \
		if [ -f "$$f" ]; then echo "keep    $$f"; \
		else cp "$$f.example" "$$f" && echo "created $$f"; fi; \
	done
	@if command -v tailscale >/dev/null 2>&1; then \
		echo "Tailscale found on the host: disabling Tailnet DNS on it"; \
		$(SUDO) tailscale set --accept-dns=false; \
	fi
	@echo "Next: fill in the .env files, then follow README step 4."

ts-ip: ## Print the Tailscale IPv4 of homelab-server (goes in the Corefile)
	@docker exec tailscale tailscale ip -4

networking-up: ## Start networking stack (creates the proxy network if missing)
	@docker network inspect $(NETWORK) >/dev/null 2>&1 || docker network create $(NETWORK)
	docker compose $(NET_ENV) up -d

networking-down: ## Stop networking stack
	docker compose $(NET_ENV) down

coredns-restart: ## Reload the Corefile after editing it
	docker compose $(NET_ENV) restart coredns

ci_cd-up: ## Start CI/CD stack (Komodo)
	docker compose $(CICD_ENV) up -d

ci_cd-down: ## Stop CI/CD stack (Komodo)
	docker compose $(CICD_ENV) down

all-up: networking-up ci_cd-up ## Start networking, then CI/CD

all-down: ci_cd-down networking-down ## Stop CI/CD, then networking
