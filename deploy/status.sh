#!/usr/bin/env bash
# Show which code revision each instance is running (or just one):
#   ./deploy/status.sh
#   ./deploy/status.sh bizeross
set -euo pipefail
cd "$(dirname "$0")/.."
echo "Local HEAD: $(git rev-parse --short HEAD)$( [ -n "$(git status --porcelain --untracked-files=no)" ] && echo ' (+ uncommitted changes)')"
for f in deploy/instances/*.env; do
  name=$(basename "$f" .env); [[ $name == _* ]] && continue
  [ -n "${1:-}" ] && [ "$1" != "$name" ] && continue
  (
    source deploy/config.sh "$name"
    rev=$("${GCLOUD_SSH[@]}" --command "cat ${APP_DIR}/current/REVISION 2>/dev/null || echo '(not deployed)'; systemctl is-active ${APP_NAME}-puma" 2>/dev/null | tr '\n' ' ') || rev="(unreachable)"
    printf '%-12s %-22s %-18s %s\n' "$name" "$PROJECT" "$VM_NAME" "$rev"
  )
done
