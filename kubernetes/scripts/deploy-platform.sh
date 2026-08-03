#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command helm kubectl sed
if [[ -z "${PUBLIC_IP:-}" ]]; then
  require_command terraform
fi

kubectl apply -f "${KUBERNETES_DIR}/manifests/platform/namespaces.yaml"

if [[ -n "${GRAFANA_ADMIN_PASSWORD:-}" ]]; then
  if ((${#GRAFANA_ADMIN_PASSWORD} < 12)); then
    printf 'Ошибка: GRAFANA_ADMIN_PASSWORD должен содержать минимум 12 символов.\n' >&2
    exit 1
  fi

  temporary_directory=$(mktemp -d)
  trap 'rm -rf -- "${temporary_directory}"' EXIT
  chmod 700 "${temporary_directory}"
  printf '%s' "${GRAFANA_ADMIN_USER:-admin}" >"${temporary_directory}/admin-user"
  printf '%s' "${GRAFANA_ADMIN_PASSWORD}" >"${temporary_directory}/admin-password"

  kubectl -n "${MONITORING_NAMESPACE}" create secret generic grafana-admin \
    --from-file=admin-user="${temporary_directory}/admin-user" \
    --from-file=admin-password="${temporary_directory}/admin-password" \
    --dry-run=client \
    -o yaml | kubectl apply -f -
elif ! kubectl -n "${MONITORING_NAMESPACE}" get secret grafana-admin >/dev/null 2>&1; then
  printf 'Ошибка: для первого запуска задайте GRAFANA_ADMIN_PASSWORD (не короче 12 символов).\n' >&2
  exit 1
fi

helm repo add prometheus-community "${PROMETHEUS_COMMUNITY_REPOSITORY}" --force-update
helm repo add ingress-nginx "${INGRESS_NGINX_REPOSITORY}" --force-update
helm repo update

# Monitoring устанавливается первым: он создаёт CRD ServiceMonitor, который
# затем использует ingress-nginx chart.
helm upgrade --install "${MONITORING_RELEASE_NAME}" \
  prometheus-community/kube-prometheus-stack \
  --version "${KUBE_PROMETHEUS_STACK_CHART_VERSION}" \
  --namespace "${MONITORING_NAMESPACE}" \
  --create-namespace \
  --values "${KUBERNETES_DIR}/helm/kube-prometheus-stack-values.yaml" \
  --atomic \
  --wait \
  --timeout 15m

helm upgrade --install "${INGRESS_RELEASE_NAME}" \
  ingress-nginx/ingress-nginx \
  --version "${INGRESS_NGINX_CHART_VERSION}" \
  --namespace "${INGRESS_NAMESPACE}" \
  --create-namespace \
  --values "${KUBERNETES_DIR}/helm/ingress-nginx-values.yaml" \
  --atomic \
  --wait \
  --timeout 10m

"${SCRIPT_DIR}/render-platform.sh"

# Helm --wait дожидается Ready controller pods, но admission webhook иногда
# начинает принимать запросы на несколько секунд позже. Повторяем только
# идемпотентный apply, чтобы первый bootstrap не падал на этой гонке старта.
grafana_ingress_applied=0
for attempt in {1..6}; do
  if kubectl apply -f "${RENDER_DIR}/platform/grafana-ingress.yaml"; then
    grafana_ingress_applied=1
    break
  fi
  printf 'Admission webhook ещё не готов (попытка %s/6); повтор через 5 секунд.\n' \
    "${attempt}" >&2
  sleep 5
done
if [[ "${grafana_ingress_applied}" != 1 ]]; then
  printf 'Ошибка: не удалось применить Grafana Ingress после 6 попыток.\n' >&2
  exit 1
fi

PUBLIC_IP=$(resolve_public_ip)
printf 'Платформа готова. Grafana: http://grafana.%s.sslip.io\n' "${PUBLIC_IP}"
