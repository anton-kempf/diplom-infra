#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ANSIBLE_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)
KUBESPRAY_DIR=${KUBESPRAY_DIR:-${ANSIBLE_DIR}/.cache/kubespray}
VENV_DIR=${VENV_DIR:-${ANSIBLE_DIR}/.venv}
INVENTORY=${INVENTORY:-${ANSIBLE_DIR}/inventory/diplom/hosts.yml}

if [[ ! -f "${INVENTORY}" ]]; then
  printf 'Inventory не найден: %s. Выполните make inventory.\n' "${INVENTORY}" >&2
  exit 1
fi

if [[ ! -f "${KUBESPRAY_DIR}/cluster.yml" || ! -x "${VENV_DIR}/bin/ansible-playbook" ]]; then
  printf 'Kubespray или virtualenv не подготовлены. Выполните make bootstrap.\n' >&2
  exit 1
fi

private_key_args=()
if [[ -n "${SSH_PRIVATE_KEY:-}" ]]; then
  if [[ ! -f "${SSH_PRIVATE_KEY}" ]]; then
    printf 'SSH_PRIVATE_KEY не найден: %s\n' "${SSH_PRIVATE_KEY}" >&2
    exit 1
  fi
  private_key_args=(--private-key "${SSH_PRIVATE_KEY}")
fi

# Upstream config задаёт roles_path, library и inventory compatibility options.
# Относительные пути в нём должны вычисляться от checkout Kubespray.
export ANSIBLE_CONFIG="${KUBESPRAY_DIR}/ansible.cfg"
cd -- "${KUBESPRAY_DIR}"
exec "${VENV_DIR}/bin/ansible-playbook" \
  -i "${INVENTORY}" \
  cluster.yml \
  --become \
  "${private_key_args[@]}" \
  "$@"
