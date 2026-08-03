#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KUBERNETES_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)

find "${SCRIPT_DIR}" -maxdepth 1 -type f -name '*.sh' -print0 | \
  while IFS= read -r -d '' script_file; do
    bash -n "${script_file}"
  done
printf 'Shell syntax: OK.\n'

mapfile -d '' yaml_files < <(find \
  "${KUBERNETES_DIR}/helm" \
  "${KUBERNETES_DIR}/manifests" \
  -type f \( -name '*.yaml' -o -name '*.yml' -o -name '*.yaml.tpl' \) -print0)

if command -v yamllint >/dev/null 2>&1; then
  yamllint -d '{extends: default, rules: {line-length: disable, document-start: disable}}' "${yaml_files[@]}"
  printf 'YAML lint: OK.\n'
elif python3 -c 'import yaml' >/dev/null 2>&1; then
  python3 -c '
import pathlib
import sys
import yaml

for name in sys.argv[1:]:
    with pathlib.Path(name).open(encoding="utf-8") as stream:
        list(yaml.safe_load_all(stream))
' "${yaml_files[@]}"
  printf 'YAML parse: OK (PyYAML).\n'
else
  printf 'YAML parse пропущен: установите yamllint или PyYAML.\n'
fi
