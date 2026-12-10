#!/usr/bin/env bash
# Show the app's recent log on an instance (add -f to follow):
#   ./deploy/logs.sh bizeross
#   ./deploy/logs.sh bizeross -f
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
shift
banner >&2
TTY=(); [ -t 0 ] && TTY=(--ssh-flag=-t)
exec "${GCLOUD_SSH[@]}" "${TTY[@]}" --command "sudo journalctl -u ${APP_NAME}-puma -n ${LINES_BACK:-200} --no-pager ${1:-}"
