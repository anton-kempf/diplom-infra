#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command helm kubectl

# Target вызывается явно как `make platform-destroy`/`make destroy`, поэтому
# удаляем только ресурсы прикладного слоя. ВМ, сеть, registry и state не трогаем.
kubectl delete namespace "${APPLICATION_NAMESPACE}" \
  --ignore-not-found=true \
  --wait=true \
  --timeout=5m

if helm status "${INGRESS_RELEASE_NAME}" -n "${INGRESS_NAMESPACE}" >/dev/null 2>&1; then
  helm uninstall "${INGRESS_RELEASE_NAME}" -n "${INGRESS_NAMESPACE}" --wait --timeout 5m
fi

if helm status "${MONITORING_RELEASE_NAME}" -n "${MONITORING_NAMESPACE}" >/dev/null 2>&1; then
  helm uninstall "${MONITORING_RELEASE_NAME}" -n "${MONITORING_NAMESPACE}" --wait --timeout 10m
fi

kubectl delete namespace "${INGRESS_NAMESPACE}" "${MONITORING_NAMESPACE}" \
  --ignore-not-found=true \
  --wait=true \
  --timeout=10m

printf 'Kubernetes workload дипломного стенда удалён. Terraform-инфраструктура не изменялась.\n'
