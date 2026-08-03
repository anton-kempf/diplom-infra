#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command kubectl base64

ADMIN_KUBECONFIG=${ADMIN_KUBECONFIG:-${KUBECONFIG:-${KUBERNETES_DIR}/../ansible/inventory/diplom/artifacts/admin.conf}}
OUTPUT_FILE=${OUTPUT_FILE:-${KUBERNETES_DIR}/.secrets/diplom-app-deployer.kubeconfig}
require_file "${ADMIN_KUBECONFIG}"

admin_cluster_server=$(kubectl --kubeconfig "${ADMIN_KUBECONFIG}" config view \
  --minify --raw -o jsonpath='{.clusters[0].cluster.server}')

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

if [[ -n "${API_SERVER:-}" ]]; then
  cluster_server=${API_SERVER}
elif is_local_or_private_server "${admin_cluster_server}"; then
  require_command terraform
  control_plane_public_ip=$(terraform_output_raw control_plane_public_ip || true)
  if [[ -z "${control_plane_public_ip}" ]]; then
    printf 'Ошибка: Terraform output control_plane_public_ip отсутствует.\n' >&2
    exit 1
  fi
  validate_ipv4 "${control_plane_public_ip}"
  cluster_server="https://${control_plane_public_ip}:6443"
else
  cluster_server=${admin_cluster_server}
fi

if [[ ! "${cluster_server}" =~ ^https://[^[:space:]]+:[0-9]+$ ]]; then
  printf 'Ошибка: некорректный API_SERVER: %s\n' "${cluster_server}" >&2
  exit 1
fi

token_base64=''
ca_data=''
for _ in {1..20}; do
  token_base64=$(kubectl --kubeconfig "${ADMIN_KUBECONFIG}" \
    -n "${APPLICATION_NAMESPACE}" get secret diplom-app-deployer-token \
    -o jsonpath='{.data.token}' 2>/dev/null || true)
  ca_data=$(kubectl --kubeconfig "${ADMIN_KUBECONFIG}" \
    -n "${APPLICATION_NAMESPACE}" get secret diplom-app-deployer-token \
    -o jsonpath='{.data.ca\.crt}' 2>/dev/null || true)
  if [[ -n "${token_base64}" && -n "${ca_data}" ]]; then
    break
  fi
  sleep 1
done

if [[ -z "${token_base64}" || -z "${ca_data}" ]]; then
  printf 'Ошибка: token Secret ещё не заполнен. Сначала примените manifests/rbac/deployer.yaml.\n' >&2
  exit 1
fi

token=$(printf '%s' "${token_base64}" | base64 --decode)
mkdir -p "$(dirname -- "${OUTPUT_FILE}")"
umask 077
temporary_file=$(mktemp "${OUTPUT_FILE}.tmp.XXXXXX")
trap 'rm -f -- "${temporary_file}"' EXIT

cat >"${temporary_file}" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: diplom
    cluster:
      server: ${cluster_server}
      certificate-authority-data: ${ca_data}
contexts:
  - name: diplom-app-deployer@diplom
    context:
      cluster: diplom
      namespace: ${APPLICATION_NAMESPACE}
      user: diplom-app-deployer
current-context: diplom-app-deployer@diplom
users:
  - name: diplom-app-deployer
    user:
      token: ${token}
EOF

chmod 600 "${temporary_file}"
mv -f -- "${temporary_file}" "${OUTPUT_FILE}"
trap - EXIT

printf 'Ограниченный kubeconfig создан: %s\n' "${OUTPUT_FILE}"
printf 'Kubernetes API endpoint для CI: %s\n' "${cluster_server}"
printf 'Проверьте доступ: KUBECONFIG=%q kubectl auth can-i patch deployment/diplom-app -n %q\n' \
  "${OUTPUT_FILE}" "${APPLICATION_NAMESPACE}"
