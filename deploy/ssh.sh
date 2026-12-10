#!/usr/bin/env bash
# Open a shell on an instance, or run one command there:
#   ./deploy/ssh.sh bizeross
#   ./deploy/ssh.sh bizeross "df -h"
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
shift
banner >&2
if [ $# -eq 0 ]; then
  exec "${GCLOUD_SSH[@]}"
else
  exec "${GCLOUD_SSH[@]}" --command "$*"
fi
