#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

forbidden_files_pattern='(^|/)(terraform\.tfstate($|\.)|backend\.hcl$|kubeconfig($|\.)|.*\.kubeconfig$|\.secrets(/|$)|.*\.(pem|p12|pfx)$|.*service-account.*\.json$)'

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  # Проверяем и tracked, и ещё не добавленные файлы. Это важно до первого
  # commit, когда `git ls-files` без `--others` вернул бы пустой список.
  files="$(git ls-files --cached --others --exclude-standard)"
else
  files="$(find . -type f -not -path './.git/*' -print)"
fi

if printf '%s\n' "$files" | grep -E "$forbidden_files_pattern"; then
  echo "ERROR: найдены файлы, которые нельзя коммитить" >&2
  exit 1
fi

secret_pattern='(BEGIN (RSA |OPENSSH |EC )?PRIVATE KEY|secret_key[[:space:]]*=[[:space:]]*"[^$<{]|token[[:space:]]*=[[:space:]]*"[^$<{])'

if command -v rg >/dev/null 2>&1; then
  if rg --hidden --glob '!.git/**' --glob '!scripts/check-secrets.sh' \
    --glob '!*.md' --glob '!*.example' --glob '!*.example.*' \
    -n -e "$secret_pattern" .; then
    echo "ERROR: найдена строка, похожая на секрет" >&2
    exit 1
  fi
fi

echo "Проверка секретов завершена: явных утечек не найдено."
