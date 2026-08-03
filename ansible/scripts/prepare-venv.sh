#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ANSIBLE_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)
KUBESPRAY_DIR=${KUBESPRAY_DIR:-${ANSIBLE_DIR}/.cache/kubespray}
VENV_DIR=${VENV_DIR:-${ANSIBLE_DIR}/.venv}
PYTHON_BIN=${PYTHON_BIN:-python3}

if [[ ! -f "${KUBESPRAY_DIR}/requirements.txt" ]]; then
  printf 'Kubespray не найден. Сначала запустите scripts/fetch-kubespray.sh.\n' >&2
  exit 1
fi

if [[ ! -x "${VENV_DIR}/bin/python" ]]; then
  "${PYTHON_BIN}" -m venv "${VENV_DIR}"
fi

"${VENV_DIR}/bin/python" -m pip install --upgrade pip
"${VENV_DIR}/bin/python" -m pip install -r "${KUBESPRAY_DIR}/requirements.txt"

printf 'Ansible-окружение готово: %s\n' "${VENV_DIR}"
