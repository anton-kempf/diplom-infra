#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command kubectl sed

kubectl apply -f "${KUBERNETES_DIR}/manifests/application/namespace.yaml"

if [[ -n "${YCR_JSON_KEY_FILE:-}" ]]; then
  "${SCRIPT_DIR}/configure-ycr-pull-secret.sh"
fi

"${SCRIPT_DIR}/render-application.sh"

kubectl apply -f "${KUBERNETES_DIR}/manifests/application/service.yaml"
kubectl apply -f "${RENDER_DIR}/application/deployment.yaml"
kubectl apply -f "${RENDER_DIR}/application/ingress.yaml"
kubectl apply -f "${KUBERNETES_DIR}/manifests/rbac/deployer.yaml"

kubectl -n "${APPLICATION_NAMESPACE}" rollout status deployment/diplom-app --timeout=5m

PUBLIC_IP=$(resolve_public_ip)
printf 'Приложение готово: http://app.%s.sslip.io\n' "${PUBLIC_IP}"
