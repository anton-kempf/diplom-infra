#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command sed
if [[ -z "${PUBLIC_IP:-}" || -z "${REGISTRY_ID:-}" ]]; then
  require_command terraform
fi

IMAGE_TAG=${APP_IMAGE_TAG:-${IMAGE_TAG:-}}
if [[ -z "${IMAGE_TAG}" ]]; then
  printf 'Ошибка: задайте APP_IMAGE_TAG (например, v1.0.0 или SHA commit).\n' >&2
  exit 1
fi

PUBLIC_IP=$(resolve_public_ip)
REGISTRY_ID=$(resolve_registry_id)

validate_ipv4 "${PUBLIC_IP}"
if [[ ! "${REGISTRY_ID}" =~ ^[a-z0-9]+$ ]]; then
  printf 'Ошибка: некорректный YCR registry ID: %s\n' "${REGISTRY_ID}" >&2
  exit 1
fi
if [[ ! "${IMAGE_TAG}" =~ ^[A-Za-z0-9]([A-Za-z0-9_.-]{0,61}[A-Za-z0-9])?$ ]]; then
  printf 'Ошибка: tag образа нельзя безопасно использовать как Kubernetes label: %s\n' "${IMAGE_TAG}" >&2
  exit 1
fi

render_file \
  "${KUBERNETES_DIR}/manifests/application/deployment.yaml.tpl" \
  "${RENDER_DIR}/application/deployment.yaml" \
  "s|\${REGISTRY_ID}|${REGISTRY_ID}|g" \
  "s|\${IMAGE_TAG}|${IMAGE_TAG}|g"

render_file \
  "${KUBERNETES_DIR}/manifests/application/ingress.yaml.tpl" \
  "${RENDER_DIR}/application/ingress.yaml" \
  "s|\${PUBLIC_IP}|${PUBLIC_IP}|g"

printf 'Манифесты приложения созданы в %s/application.\n' "${RENDER_DIR}"
printf 'Образ: cr.yandex/%s/diplom-app:%s\n' "${REGISTRY_ID}" "${IMAGE_TAG}"
printf 'URL приложения: http://app.%s.sslip.io\n' "${PUBLIC_IP}"
