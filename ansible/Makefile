SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

TERRAFORM_DIR ?= ../terraform/infrastructure
INVENTORY ?= inventory/diplom/hosts.yml

.PHONY: help bootstrap prepare fetch venv inventory inventory-check ping cluster facts kubeconfig

help: ## Показать доступные команды
	@awk 'BEGIN {FS = ":.*## "; printf "Использование: make <цель>\n\n"} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-18s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

bootstrap: fetch venv ## Скачать закреплённый Kubespray и подготовить virtualenv

prepare: bootstrap ## Alias для корневого Makefile

fetch: ## Скачать закреплённую версию Kubespray
	@./scripts/fetch-kubespray.sh

venv: ## Установить зависимости Kubespray в локальный virtualenv
	@./scripts/prepare-venv.sh

inventory: ## Сгенерировать inventory из Terraform outputs
	@TERRAFORM_DIR="$(abspath $(TERRAFORM_DIR))" OUTPUT_FILE="$(abspath $(INVENTORY))" ./scripts/generate-inventory.sh

inventory-check: ## Проверить структуру inventory без соединения с узлами
	@ANSIBLE_CONFIG="$(CURDIR)/ansible.cfg" .venv/bin/ansible-inventory -i "$(INVENTORY)" --graph

ping: ## Проверить SSH/Ansible-доступ ко всем узлам
	@ANSIBLE_CONFIG="$(CURDIR)/ansible.cfg" .venv/bin/ansible -i "$(INVENTORY)" all -m ping $(if $(SSH_PRIVATE_KEY),--private-key "$(SSH_PRIVATE_KEY)",)

facts: ## Собрать минимальные факты с узлов
	@ANSIBLE_CONFIG="$(CURDIR)/ansible.cfg" .venv/bin/ansible -i "$(INVENTORY)" all -m setup -a 'filter=ansible_distribution*' $(if $(SSH_PRIVATE_KEY),--private-key "$(SSH_PRIVATE_KEY)",)

cluster: ## Установить/обновить Kubernetes через Kubespray
	@INVENTORY="$(abspath $(INVENTORY))" SSH_PRIVATE_KEY="$(SSH_PRIVATE_KEY)" ./scripts/run-kubespray.sh

kubeconfig: ## Безопасно добавить diplom context в ~/.kube/config
	@SOURCE_KUBECONFIG="$(CURDIR)/inventory/diplom/artifacts/admin.conf" TERRAFORM_DIR="$(abspath $(TERRAFORM_DIR))" FORCE="$(FORCE)" ACTIVATE_CONTEXT="$(if $(ACTIVATE_CONTEXT),$(ACTIVATE_CONTEXT),1)" ./scripts/install-kubeconfig.sh
