#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ANSIBLE_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)
TERRAFORM_DIR=${TERRAFORM_DIR:-${ANSIBLE_DIR}/../terraform/infrastructure}
OUTPUT_FILE=${OUTPUT_FILE:-${ANSIBLE_DIR}/inventory/diplom/hosts.yml}
ANSIBLE_USER=${ANSIBLE_USER:-}

for command_name in terraform jq; do
  if ! command -v "${command_name}" >/dev/null 2>&1; then
    printf 'Ошибка: требуется команда %s.\n' "${command_name}" >&2
    exit 1
  fi
done

if [[ ! -d "${TERRAFORM_DIR}" ]]; then
  printf 'Ошибка: каталог Terraform не найден: %s\n' "${TERRAFORM_DIR}" >&2
  exit 1
fi

terraform_outputs=$(terraform -chdir="${TERRAFORM_DIR}" output -json)

# Пользователь берётся из составного Terraform output, но его по-прежнему можно
# явно переопределить переменной окружения для нестандартного inventory.
if [[ -z "${ANSIBLE_USER}" ]]; then
  ANSIBLE_USER=$(jq -er '.ansible_inventory.value.ssh_user // "ubuntu"' \
    <<<"${terraform_outputs}")
fi
if [[ ! "${ANSIBLE_USER}" =~ ^[a-z_][a-z0-9_-]{0,30}$ ]]; then
  printf 'Ошибка: некорректный ANSIBLE_USER: %s\n' "${ANSIBLE_USER}" >&2
  exit 1
fi

control_plane_public_ip=$(jq -er '.control_plane_public_ip.value | select(type == "string" and length > 0)' \
  <<<"${terraform_outputs}") || {
  printf 'Ошибка: Terraform output control_plane_public_ip отсутствует или пуст.\n' >&2
  exit 1
}

control_plane_private_ip=$(jq -er '.control_plane_private_ip.value | select(type == "string" and length > 0)' \
  <<<"${terraform_outputs}") || {
  printf 'Ошибка: Terraform output control_plane_private_ip отсутствует или пуст.\n' >&2
  exit 1
}

worker_private_ips=$(jq -ec '.worker_private_ips.value | select(type == "object" and length > 0)' \
  <<<"${terraform_outputs}") || {
  printf 'Ошибка: Terraform output worker_private_ips должен быть непустым map(name => IP).\n' >&2
  exit 1
}

if ! jq -e 'all(to_entries[]; (.key | type == "string" and length > 0) and (.value | type == "string" and length > 0))' \
  <<<"${worker_private_ips}" >/dev/null; then
  printf 'Ошибка: worker_private_ips содержит некорректное имя узла или IP.\n' >&2
  exit 1
fi

mkdir -p "$(dirname -- "${OUTPUT_FILE}")"
temporary_file=$(mktemp "${OUTPUT_FILE}.tmp.XXXXXX")
trap 'rm -f -- "${temporary_file}"' EXIT

# JSON является корректным YAML. Такой способ не требует yq и исключает ошибки
# экранирования при подстановке адресов из Terraform.
jq -n \
  --arg user "${ANSIBLE_USER}" \
  --arg control_public "${control_plane_public_ip}" \
  --arg control_private "${control_plane_private_ip}" \
  --argjson workers "${worker_private_ips}" '
  def empty_hosts($names):
    $names | map({key: ., value: {}}) | from_entries;

  ($workers | to_entries | map({
    key: .key,
    value: {
      ansible_host: .value,
      ip: .value,
      access_ip: .value,
      ansible_ssh_common_args: (
        "-o ProxyJump=" + $user + "@" + $control_public
        + " -o StrictHostKeyChecking=accept-new"
      )
    }
  }) | from_entries) as $worker_hosts |
  ($workers | keys | sort) as $worker_names |
  {
    all: {
      vars: {
        ansible_user: $user,
        supplementary_addresses_in_ssl_keys: [$control_public]
      },
      hosts: ({
        "control-plane": {
          ansible_host: $control_public,
          ip: $control_private,
          access_ip: $control_private,
          ansible_ssh_common_args: "-o StrictHostKeyChecking=accept-new"
        }
      } + $worker_hosts),
      children: {
        kube_control_plane: {hosts: {"control-plane": {}}},
        etcd: {hosts: {"control-plane": {}}},
        kube_node: {hosts: empty_hosts($worker_names)},
        k8s_cluster: {
          children: {
            kube_control_plane: {},
            kube_node: {}
          }
        },
        calico_rr: {hosts: {}}
      }
    }
  }
' >"${temporary_file}"

chmod 600 "${temporary_file}"
mv -f -- "${temporary_file}" "${OUTPUT_FILE}"
trap - EXIT

printf 'Inventory создан: %s\n' "${OUTPUT_FILE}"
printf 'Control plane: public %s, private %s; workers: %s.\n' \
  "${control_plane_public_ip}" "${control_plane_private_ip}" \
  "$(jq -r 'keys | join(", ")' <<<"${worker_private_ips}")"
