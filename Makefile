.PHONY: help setup networking-up networking-down ci_cd-up ci_cd-down all-up all-down

help: ## Show available commands
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

setup: ## Pre-create required directories and copy .example configs
	tailscale set --accept-dns=false
	cp --update=none networking/.env.example networking/.env || true
	cp --update=none networking/coredns/Corefile.example networking/coredns/Corefile || true
	cp --update=none ci_cd/.env.example ci_cd/.env || true
	cp --update=none ci_cd/komodo/config/core.config.toml.example monitoring/komodo/config/core.config.toml || true

networking-up: ## Start networking stack (creates proxy network if missing)
	docker network inspect homelab-proxy >/dev/null 2>&1 || docker network create homelab-proxy
	docker compose --env-file ./networking/.env -f ./networking/docker-compose.yaml up -d

networking-down: ## Stop networking stack
	docker compose --env-file ./networking/.env -f ./networking/docker-compose.yaml down

ci_cd-up: ## Start CI/CD (monitoring/Komodo) stack
	docker compose --env-file ./ci_cd/.env -f ./ci_cd/docker-compose.yaml up -d

ci_cd-down: ## Stop CI/CD (monitoring/Komodo) stack
	docker compose --env-file ./ci_cd/.env -f ./ci_cd/docker-compose.yaml down

all-up: networking-up ci_cd-up ## Start all core stacks

all-down: ci_cd-down networking-down ## Stop all core stacks
