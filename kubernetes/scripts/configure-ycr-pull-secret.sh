#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command docker kubectl

if [[ -z "${YCR_JSON_KEY_FILE:-}" ]]; then
  printf 'Ошибка: задайте YCR_JSON_KEY_FILE с JSON authorized key puller-аккаунта.\n' >&2
  exit 1
fi
require_file "${YCR_JSON_KEY_FILE}"

temporary_directory=$(mktemp -d)
trap 'rm -rf -- "${temporary_directory}"' EXIT
chmod 700 "${temporary_directory}"

DOCKER_CONFIG="${temporary_directory}" docker login \
  --username json_key \
  --password-stdin \
  cr.yandex <"${YCR_JSON_KEY_FILE}"

kubectl -n "${APPLICATION_NAMESPACE}" create secret generic ycr-pull-secret \
  --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson="${temporary_directory}/config.json" \
  --dry-run=client \
  -o yaml | kubectl apply -f -

# Подключаем pull secret к default ServiceAccount. Токен этого аккаунта в pod
# всё равно не монтируется (automountServiceAccountToken: false).
kubectl -n "${APPLICATION_NAMESPACE}" patch serviceaccount default \
  --type merge \
  --patch '{"imagePullSecrets":[{"name":"ycr-pull-secret"}]}'

printf 'Secret %s/ycr-pull-secret создан или обновлён.\n' "${APPLICATION_NAMESPACE}"
