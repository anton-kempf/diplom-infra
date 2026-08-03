SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

.PHONY: help doctor fmt terraform-validate validate secrets-check inventory kubespray-prepare cluster kubeconfig platform application platform-destroy

help: ## Показать доступные команды
	@awk 'BEGIN {FS = ":.*## "; printf "Использование: make <target>\n\n"} /^[a-zA-Z0-9_.-]+:.*## / {printf "  %-20s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

doctor: ## Проверить локальные CLI
	@missing=0; \
	for command in terraform yc git python3 curl kubectl helm docker jq ssh sed base64; do \
		if command -v "$$command" >/dev/null 2>&1; then \
			printf '%-20s %s\n' "$$command" "OK"; \
		else \
			printf '%-20s %s\n' "$$command" "MISSING"; \
			missing=1; \
		fi; \
	done; \
	if [[ -x ansible/.venv/bin/ansible-playbook ]]; then \
		printf '%-20s %s\n' 'ansible (venv)' 'OK'; \
	else \
		printf '%-20s %s\n' 'ansible (venv)' 'NOT PREPARED'; \
	fi; \
	exit "$$missing"

fmt: ## Форматировать Terraform и проверить shell scripts
	terraform -chdir=terraform/bootstrap fmt -recursive
	terraform -chdir=terraform/infrastructure fmt -recursive
	@find ansible/scripts kubernetes/scripts scripts -type f -name '*.sh' -print0 | xargs -0 -r -n1 bash -n

terraform-validate: ## Проверить оба Terraform root module (после terraform init)
	terraform -chdir=terraform/bootstrap validate
	terraform -chdir=terraform/infrastructure validate

validate: ## Запустить доступные локальные проверки
	$(MAKE) fmt
	$(MAKE) terraform-validate
	$(MAKE) -C kubernetes validate
	@if command -v yamllint >/dev/null 2>&1; then yamllint ansible/inventory/diplom/group_vars; fi
	$(MAKE) secrets-check

secrets-check: ## Проверить repository на случайно добавленные секреты
	@./scripts/check-secrets.sh

inventory: ## Сформировать Kubespray inventory из Terraform outputs
	$(MAKE) -C ansible inventory

kubespray-prepare: ## Подготовить закреплённую версию Kubespray
	$(MAKE) -C ansible prepare

cluster: ## Установить или обновить Kubernetes через Kubespray
	$(MAKE) -C ansible cluster

kubeconfig: ## Получить административный kubeconfig
	$(MAKE) -C ansible kubeconfig

platform: ## Установить ingress-nginx и monitoring stack
	$(MAKE) -C kubernetes platform

application: ## Развернуть тестовое приложение
	$(MAKE) -C kubernetes application

platform-destroy: ## Удалить прикладные Helm releases и manifests
	$(MAKE) -C kubernetes destroy
