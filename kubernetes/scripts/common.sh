#!/usr/bin/env bash

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KUBERNETES_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)

# shellcheck source=../versions.env
source "${KUBERNETES_DIR}/versions.env"

if [[ -f "${KUBERNETES_DIR}/.env" ]]; then
  # shellcheck disable=SC1091
  source "${KUBERNETES_DIR}/.env"
fi

# kubectl и helm читают kubeconfig из переменной окружения, поэтому значение из
# локального .env должно быть экспортировано дочерним процессам.
if [[ -n "${KUBECONFIG:-}" ]]; then
  export KUBECONFIG
fi

TERRAFORM_DIR=${TERRAFORM_DIR:-${KUBERNETES_DIR}/../terraform/infrastructure}
RENDER_DIR=${RENDER_DIR:-${KUBERNETES_DIR}/.rendered}

require_command() {
  local command_name
  for command_name in "$@"; do
    if ! command -v "${command_name}" >/dev/null 2>&1; then
      printf 'Ошибка: требуется команда %s.\n' "${command_name}" >&2
      exit 1
    fi
  done
}

require_file() {
  local file_path=$1
  if [[ ! -f "${file_path}" ]]; then
    printf 'Ошибка: файл не найден: %s\n' "${file_path}" >&2
    exit 1
  fi
}

terraform_output_raw() {
  local output_name=$1
  terraform -chdir="${TERRAFORM_DIR}" output -raw "${output_name}" 2>/dev/null
}

resolve_public_ip() {
  if [[ -n "${PUBLIC_IP:-}" ]]; then
    printf '%s' "${PUBLIC_IP}"
    return
  fi

  local value
  value=$(terraform_output_raw ingress_public_ip || true)
  if [[ -z "${value}" ]]; then
    value=$(terraform_output_raw load_balancer_public_ip || true)
  fi

  if [[ -z "${value}" ]]; then
    printf 'Ошибка: задайте PUBLIC_IP либо Terraform output ingress_public_ip/load_balancer_public_ip.\n' >&2
    exit 1
  fi
  printf '%s' "${value}"
}

resolve_registry_id() {
  if [[ -n "${REGISTRY_ID:-}" ]]; then
    printf '%s' "${REGISTRY_ID}"
    return
  fi

  local value
  value=$(terraform_output_raw registry_id || true)
  if [[ -z "${value}" ]]; then
    printf 'Ошибка: задайте REGISTRY_ID либо Terraform output registry_id.\n' >&2
    exit 1
  fi
  printf '%s' "${value}"
}

validate_ipv4() {
  local address=$1
  local octet
  local -a octets

  if [[ ! "${address}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Ошибка: некорректный публичный IPv4: %s\n' "${address}" >&2
    exit 1
  fi

  IFS=. read -r -a octets <<<"${address}"
  for octet in "${octets[@]}"; do
    if ((10#${octet} > 255)); then
      printf 'Ошибка: некорректный публичный IPv4: %s\n' "${address}" >&2
      exit 1
    fi
  done
}

render_file() {
  local source_file=$1
  local destination_file=$2
  shift 2

  local temporary_file
  mkdir -p "$(dirname -- "${destination_file}")"
  temporary_file=$(mktemp "${destination_file}.tmp.XXXXXX")

  local -a sed_arguments=()
  local replacement
  for replacement in "$@"; do
    sed_arguments+=(-e "${replacement}")
  done

  sed "${sed_arguments[@]}" "${source_file}" >"${temporary_file}"
  mv -f -- "${temporary_file}" "${destination_file}"
}
