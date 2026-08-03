#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

require_command sed
if [[ -z "${PUBLIC_IP:-}" ]]; then
  require_command terraform
fi

PUBLIC_IP=$(resolve_public_ip)
validate_ipv4 "${PUBLIC_IP}"

render_file \
  "${KUBERNETES_DIR}/manifests/platform/grafana-ingress.yaml.tpl" \
  "${RENDER_DIR}/platform/grafana-ingress.yaml" \
  "s|\${PUBLIC_IP}|${PUBLIC_IP}|g"

printf 'Манифест Grafana создан: %s\n' "${RENDER_DIR}/platform/grafana-ingress.yaml"
printf 'URL Grafana: http://grafana.%s.sslip.io\n' "${PUBLIC_IP}"
