#!/usr/bin/env bash
# Upload an instance's settings file to its server and restart the app.
#   ./deploy/push_env.sh omnizord              # uploads .env.omnizord
#   ENV_FILE=other.env ./deploy/push_env.sh omnizord
# The server's previous shared/.env is kept as shared/.env.bak.<timestamp>.
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
ENV_FILE="${ENV_FILE:-.env.${INSTANCE}}"
[ -f "$ENV_FILE" ] || { echo "Missing ${ENV_FILE}" >&2; exit 1; }
if grep -qE "localhost|127\.0\.0\.1" "$ENV_FILE"; then
  echo "${ENV_FILE} still points at localhost - refusing to upload." >&2; exit 1
fi
banner
"${GCLOUD_SCP[@]}" "$ENV_FILE" "${VM_NAME}:/tmp/app.env"
"${GCLOUD_SSH[@]}" --command "sudo bash -s" <<REMOTE
set -euo pipefail
E=${APP_DIR}/shared/.env
[ -f \$E ] && cp -p \$E \$E.bak.\$(date +%Y%m%d%H%M%S)
install -o ${APP_USER} -g ${APP_USER} -m 600 /tmp/app.env \$E && rm /tmp/app.env
if systemctl list-unit-files ${APP_NAME}-puma.service >/dev/null 2>&1 && [ -e ${APP_DIR}/current ]; then
  systemctl restart ${APP_NAME}-puma && sleep 5 && echo "App restarted: \$(systemctl is-active ${APP_NAME}-puma)"
else
  echo "Settings uploaded (app not deployed yet - they apply on first deploy)."
fi
REMOTE
