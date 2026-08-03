SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

TERRAFORM_DIR ?= ../terraform/infrastructure
ADMIN_KUBECONFIG ?= ../ansible/inventory/diplom/artifacts/admin.conf
APP_IMAGE_TAG ?= v1.0.0

.PHONY: help validate render-platform render-app platform app application ycr-secret deployer-kubeconfig status destroy

help: ## Показать доступные команды
	@awk 'BEGIN {FS = ":.*## "; printf "Использование: make <цель>\n\n"} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-22s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

validate: ## Локально проверить shell и YAML без обращения к кластеру
	@./scripts/validate.sh

render-platform: ## Сформировать Ingress Grafana из PUBLIC_IP/Terraform output
	@TERRAFORM_DIR="$(abspath $(TERRAFORM_DIR))" ./scripts/render-platform.sh

render-app: ## Сформировать Deployment и Ingress приложения
	@TERRAFORM_DIR="$(abspath $(TERRAFORM_DIR))" APP_IMAGE_TAG="$(APP_IMAGE_TAG)" ./scripts/render-application.sh

platform: ## Установить monitoring и ingress-nginx закреплённых версий
	@TERRAFORM_DIR="$(abspath $(TERRAFORM_DIR))" ./scripts/deploy-platform.sh

ycr-secret: ## Создать imagePullSecret из YCR_JSON_KEY_FILE
	@./scripts/configure-ycr-pull-secret.sh

app: ## Развернуть приложение (APP_IMAGE_TAG, по умолчанию v1.0.0)
	@TERRAFORM_DIR="$(abspath $(TERRAFORM_DIR))" APP_IMAGE_TAG="$(APP_IMAGE_TAG)" ./scripts/deploy-application.sh

application: app ## Alias для корневого Makefile

deployer-kubeconfig: ## Создать ограниченный kubeconfig для CI/CD
	@ADMIN_KUBECONFIG="$(abspath $(ADMIN_KUBECONFIG))" OUTPUT_FILE="$(CURDIR)/.secrets/diplom-app-deployer.kubeconfig" ./scripts/generate-deployer-kubeconfig.sh

status: ## Показать основные ресурсы платформы и приложения
	@kubectl get nodes -o wide
	@kubectl get pods -A
	@kubectl get ingress -A

destroy: ## Удалить приложение, Helm releases и их namespaces
	@./scripts/destroy-platform.sh
