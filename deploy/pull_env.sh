#!/usr/bin/env bash
# Copy an instance's server settings (shared/.env) to a local file, e.g. to start a
# new instance from an existing one:
#   ./deploy/pull_env.sh bizeross .env.omnizord     # then edit the domain/brand values
# The file is git-ignored (.env.*) and written with mode 600.
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
OUT="${2:-.env.${INSTANCE}}"
[ -e "$OUT" ] && { echo "${OUT} already exists - not overwriting." >&2; exit 1; }
banner >&2
umask 077
"${GCLOUD_SSH[@]}" --command "sudo cat ${APP_DIR}/shared/.env" > "$OUT"
echo "Wrote ${OUT} ($(grep -c '=' "$OUT") settings). Values pointing at this instance's domain:" >&2
grep -nE "https?://" "$OUT" | sed -E 's/^([0-9]+:[^=]*=).*(https?:\/\/[^/" ]*).*/\1 \2.../' >&2 || true
