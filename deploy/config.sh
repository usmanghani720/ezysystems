# Shared settings for the deploy scripts.
# Every script takes the instance name as its first argument; per-instance
# settings live in deploy/instances/<name>.env.
#   source deploy/config.sh "<instance>"
DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP_NAME="bayoudigital"
APP_USER="deploy"
APP_DIR="/var/www/${APP_NAME}"
RUBY_VERSION="$(cat "${DEPLOY_DIR}/../.ruby-version")"

list_instances() {
  local f
  for f in "${DEPLOY_DIR}"/instances/*.env; do
    f=$(basename "$f" .env)
    [[ $f == _* ]] || echo "$f"
  done
}

INSTANCE="${1:-}"
if [ -z "$INSTANCE" ] || [ ! -f "${DEPLOY_DIR}/instances/${INSTANCE}.env" ] || [[ $INSTANCE == _* ]]; then
  [ -n "$INSTANCE" ] && echo "Unknown instance: ${INSTANCE}" >&2
  echo "Usage: $0 <instance> ..." >&2
  echo "Instances (deploy/instances/*.env):" >&2
  list_instances | sed 's/^/  /' >&2
  exit 1
fi

# Defaults, then the instance file overrides them
ZONE=us-central1-a
REGION=us-central1
MACHINE_TYPE=e2-small
ENABLE_CRON=1
SERVER_NAMES="_"
# shellcheck disable=SC1090
source "${DEPLOY_DIR}/instances/${INSTANCE}.env"
: "${PROJECT:?PROJECT missing in instances/${INSTANCE}.env}"
: "${VM_NAME:?VM_NAME missing in instances/${INSTANCE}.env}"

GCLOUD_SSH=(gcloud compute ssh "${VM_NAME}" --project="${PROJECT}" --zone="${ZONE}")
GCLOUD_SCP=(gcloud compute scp --project="${PROJECT}" --zone="${ZONE}")

banner() {
  echo "==> ${INSTANCE}: ${VM_NAME} (project ${PROJECT}, ${ZONE}) - ${SERVER_NAMES}"
}
