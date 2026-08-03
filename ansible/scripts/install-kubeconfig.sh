#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ANSIBLE_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)
SOURCE_KUBECONFIG=${SOURCE_KUBECONFIG:-${ANSIBLE_DIR}/inventory/diplom/artifacts/admin.conf}
DESTINATION_KUBECONFIG=${DESTINATION_KUBECONFIG:-${HOME:?HOME is not set}/.kube/config}
CLUSTER_NAME=${CLUSTER_NAME:-diplom}
USER_NAME=${USER_NAME:-diplom-admin}
CONTEXT_NAME=${CONTEXT_NAME:-diplom-admin@diplom}
ACTIVATE_CONTEXT=${ACTIVATE_CONTEXT:-1}
FORCE=${FORCE:-0}
TERRAFORM_DIR=${TERRAFORM_DIR:-${ANSIBLE_DIR}/../terraform/infrastructure}

for command_name in kubectl jq; do
  if ! command -v "${command_name}" >/dev/null 2>&1; then
    printf 'Ошибка: требуется команда %s.\n' "${command_name}" >&2
    exit 1
  fi
done

if [[ ! -s "${SOURCE_KUBECONFIG}" ]]; then
  printf 'Ошибка: Kubespray kubeconfig не найден: %s\n' "${SOURCE_KUBECONFIG}" >&2
  printf 'Сначала выполните make cluster.\n' >&2
  exit 1
fi
if [[ "${SOURCE_KUBECONFIG}" == "${DESTINATION_KUBECONFIG}" ]]; then
  printf 'Ошибка: SOURCE_KUBECONFIG и DESTINATION_KUBECONFIG совпадают.\n' >&2
  exit 1
fi
if [[ "${ACTIVATE_CONTEXT}" != 0 && "${ACTIVATE_CONTEXT}" != 1 ]]; then
  printf 'Ошибка: ACTIVATE_CONTEXT должен быть 0 или 1.\n' >&2
  exit 1
fi
if [[ "${FORCE}" != 0 && "${FORCE}" != 1 ]]; then
  printf 'Ошибка: FORCE должен быть 0 или 1.\n' >&2
  exit 1
fi

destination_directory=$(dirname -- "${DESTINATION_KUBECONFIG}")
mkdir -p "${destination_directory}"
umask 077
# Temp находится рядом с destination, поэтому финальный mv остаётся атомарным
# даже если системный /tmp расположен на другой файловой системе.
working_directory=$(mktemp -d "${destination_directory}/.diplom-kubeconfig.XXXXXX")
trap 'rm -rf -- "${working_directory}"' EXIT

# --flatten встраивает CA/client certificates: итоговый config не зависит от
# путей внутри Kubespray artifacts.
kubectl --kubeconfig "${SOURCE_KUBECONFIG}" config view \
  --minify \
  --flatten \
  --raw \
  -o json >"${working_directory}/source.json"

source_server=$(jq -er '.clusters[0].cluster.server | select(type == "string" and length > 0)' \
  "${working_directory}/source.json")

is_local_or_private_server() {
  local server=$1
  local host second_octet

  host=${server#https://}
  host=${host%%:*}
  case "${host}" in
    localhost | 127.* | 10.* | 192.168.* | '[::1]' | *.local | *.internal)
      return 0
      ;;
  esac
  if [[ "${host}" =~ ^172\.([0-9]+)\. ]]; then
    second_octet=${BASH_REMATCH[1]}
    if ((second_octet >= 16 && second_octet <= 31)); then
      return 0
    fi
  fi
  return 1
}

validate_ipv4() {
  local address=$1
  local octet
  local -a octets

  if [[ ! "${address}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Ошибка: некорректный public IPv4: %s\n' "${address}" >&2
    exit 1
  fi
  IFS=. read -r -a octets <<<"${address}"
  for octet in "${octets[@]}"; do
    if ((10#${octet} > 255)); then
      printf 'Ошибка: некорректный public IPv4: %s\n' "${address}" >&2
      exit 1
    fi
  done
}

if [[ -n "${API_SERVER:-}" ]]; then
  destination_server=${API_SERVER}
elif [[ -n "${CONTROL_PLANE_PUBLIC_IP:-}" ]]; then
  validate_ipv4 "${CONTROL_PLANE_PUBLIC_IP}"
  destination_server="https://${CONTROL_PLANE_PUBLIC_IP}:6443"
elif is_local_or_private_server "${source_server}"; then
  if ! command -v terraform >/dev/null 2>&1; then
    printf 'Ошибка: endpoint %s локальный, а terraform не найден.\n' "${source_server}" >&2
    printf 'Задайте API_SERVER или CONTROL_PLANE_PUBLIC_IP.\n' >&2
    exit 1
  fi
  control_plane_public_ip=$(terraform -chdir="${TERRAFORM_DIR}" output -raw control_plane_public_ip 2>/dev/null || true)
  if [[ -z "${control_plane_public_ip}" ]]; then
    printf 'Ошибка: не удалось прочитать Terraform output control_plane_public_ip.\n' >&2
    exit 1
  fi
  validate_ipv4 "${control_plane_public_ip}"
  destination_server="https://${control_plane_public_ip}:6443"
else
  destination_server=${source_server}
fi

if [[ ! "${destination_server}" =~ ^https://[^[:space:]]+:[0-9]+$ ]]; then
  printf 'Ошибка: некорректный Kubernetes API endpoint: %s\n' "${destination_server}" >&2
  exit 1
fi

jq \
  --arg cluster "${CLUSTER_NAME}" \
  --arg user "${USER_NAME}" \
  --arg context "${CONTEXT_NAME}" \
  --arg server "${destination_server}" '
    if (.clusters | length) != 1 or (.users | length) != 1 or (.contexts | length) != 1 then
      error("source kubeconfig must contain one minified cluster, user and context")
    else
      .clusters[0].name = $cluster
      | .clusters[0].cluster.server = $server
      | .users[0].name = $user
      | .contexts[0].name = $context
      | .contexts[0].context.cluster = $cluster
      | .contexts[0].context.user = $user
      | ."current-context" = $context
    end
  ' "${working_directory}/source.json" >"${working_directory}/diplom.json"

backup_file=''
if [[ -s "${DESTINATION_KUBECONFIG}" ]]; then
  # Не flatten существующий config: чужие contexts могут ссылаться на
  # недоступные сейчас внешние сертификаты. Их нужно сохранить как есть.
  kubectl --kubeconfig "${DESTINATION_KUBECONFIG}" config view \
    --raw \
    -o json >"${working_directory}/existing.json"

  collision=$(jq -r \
    --arg cluster "${CLUSTER_NAME}" \
    --arg user "${USER_NAME}" \
    --arg context "${CONTEXT_NAME}" '
      ([.clusters[]?.name, .users[]?.name, .contexts[]?.name]
        | any(. == $cluster or . == $user or . == $context))
    ' "${working_directory}/existing.json")

  if [[ "${collision}" == true && "${FORCE}" != 1 ]]; then
    printf 'Ошибка: в %s уже есть объект с именем %s, %s или %s.\n' \
      "${DESTINATION_KUBECONFIG}" "${CLUSTER_NAME}" "${USER_NAME}" "${CONTEXT_NAME}" >&2
    printf 'Повторите с FORCE=1; перед заменой будет создан backup.\n' >&2
    exit 1
  fi

  backup_file="${DESTINATION_KUBECONFIG}.backup.$(date -u +%Y%m%dT%H%M%SZ).$$"
  cp -- "${DESTINATION_KUBECONFIG}" "${backup_file}"
  chmod 600 "${backup_file}"

  jq -s \
    --arg cluster "${CLUSTER_NAME}" \
    --arg user "${USER_NAME}" \
    --arg context "${CONTEXT_NAME}" \
    --argjson activate "${ACTIVATE_CONTEXT}" '
      .[0] as $old
      | .[1] as $new
      | $old
      | .clusters = (((.clusters // []) | map(select(.name != $cluster))) + $new.clusters)
      | .users = (((.users // []) | map(select(.name != $user))) + $new.users)
      | .contexts = (((.contexts // []) | map(select(.name != $context))) + $new.contexts)
      | ."current-context" = (
          if $activate == 1 or ((."current-context" // "") | length) == 0
          then $context
          else ."current-context"
          end
        )
    ' "${working_directory}/existing.json" "${working_directory}/diplom.json" \
    >"${working_directory}/merged.json"
else
  cp -- "${working_directory}/diplom.json" "${working_directory}/merged.json"
fi

# Проверяем итоговый файл до атомарной замены destination.
kubectl --kubeconfig "${working_directory}/merged.json" config view --raw >/dev/null
chmod 600 "${working_directory}/merged.json"
mv -f -- "${working_directory}/merged.json" "${DESTINATION_KUBECONFIG}"

printf 'Kubeconfig установлен: %s\n' "${DESTINATION_KUBECONFIG}"
printf 'Kubernetes API endpoint: %s\n' "${destination_server}"
if [[ -n "${backup_file}" ]]; then
  printf 'Backup прежнего файла: %s\n' "${backup_file}"
fi
if [[ "${ACTIVATE_CONTEXT}" == 1 ]]; then
  printf 'Активный context: %s\n' "${CONTEXT_NAME}"
else
  printf 'Context %s добавлен без смены текущего.\n' "${CONTEXT_NAME}"
fi
