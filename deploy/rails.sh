#!/usr/bin/env bash
# Run a Rails command in the current release on an instance, as the app user
# with the production env loaded:
#   ./deploy/rails.sh bizeross shipping:backfill
#   ./deploy/rails.sh bizeross console
#   ./deploy/rails.sh bizeross runner 'puts Customer.count'
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
shift
[ $# -gt 0 ] || { echo "Usage: $0 <instance> <rails args...>" >&2; exit 1; }
banner >&2

# Build the remote script locally (args shell-quoted), ship it base64-encoded so
# no quoting survives the ssh hop, and run it with the terminal attached.
SCRIPT="set -a; . ${APP_DIR}/shared/.env.server; set +a
cd ${APP_DIR}/current
exec bundle exec rails $(printf '%q ' "$@")"
B64=$(printf '%s' "$SCRIPT" | base64 | tr -d '\n')
REMOTE="f=\$(mktemp) && echo ${B64} | base64 -d > \$f && chmod 644 \$f && sudo -u ${APP_USER} -H bash -l \$f; rc=\$?; rm -f \$f; exit \$rc"

TTY=(); [ -t 0 ] && TTY=(--ssh-flag=-t)
exec "${GCLOUD_SSH[@]}" "${TTY[@]}" --command "$REMOTE"
