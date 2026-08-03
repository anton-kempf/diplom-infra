#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ANSIBLE_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)

# shellcheck source=../versions.env
source "${ANSIBLE_DIR}/versions.env"

KUBESPRAY_DIR=${KUBESPRAY_DIR:-${ANSIBLE_DIR}/.cache/kubespray}

if [[ -d "${KUBESPRAY_DIR}/.git" ]]; then
  current_tag=$(git -C "${KUBESPRAY_DIR}" describe --tags --exact-match 2>/dev/null || true)
  if [[ "${current_tag}" != "${KUBESPRAY_VERSION}" ]]; then
    printf 'Ошибка: %s уже существует, но содержит Kubespray %s вместо %s.\n' \
      "${KUBESPRAY_DIR}" "${current_tag:-без точного тега}" "${KUBESPRAY_VERSION}" >&2
    printf 'Удалите локальный каталог .cache/kubespray и повторите команду.\n' >&2
    exit 1
  fi

  printf 'Kubespray %s уже загружен.\n' "${KUBESPRAY_VERSION}"
  exit 0
fi

if [[ -e "${KUBESPRAY_DIR}" ]]; then
  printf 'Ошибка: путь %s занят и не является Git-репозиторием.\n' "${KUBESPRAY_DIR}" >&2
  exit 1
fi

mkdir -p "$(dirname -- "${KUBESPRAY_DIR}")"
git clone --depth 1 --branch "${KUBESPRAY_VERSION}" \
  "${KUBESPRAY_REPOSITORY}" "${KUBESPRAY_DIR}"

git -C "${KUBESPRAY_DIR}" describe --tags --exact-match | grep -Fx "${KUBESPRAY_VERSION}" >/dev/null
printf 'Загружен Kubespray %s.\n' "${KUBESPRAY_VERSION}"
