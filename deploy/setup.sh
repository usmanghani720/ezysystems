#!/usr/bin/env bash
# One-time: provision the VM and upload the app's .env.
# Run locally after create_vm.sh: ./deploy/setup.sh
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh
SSH="gcloud compute ssh ${VM_NAME} --project=${PROJECT} --zone=${ZONE} --command"
SCP="gcloud compute scp --project=${PROJECT} --zone=${ZONE}"

$SCP deploy/setup_server.sh "${VM_NAME}:/tmp/setup_server.sh"
$SSH "sudo bash /tmp/setup_server.sh '${RUBY_VERSION}' '${APP_NAME}' '${APP_USER}' '${APP_DIR}'"

# App settings (Stripe keys, website config, ...) from the local .env
$SCP .env "${VM_NAME}:/tmp/app.env"
$SSH "sudo install -o ${APP_USER} -g ${APP_USER} -m 600 /tmp/app.env ${APP_DIR}/shared/.env && rm /tmp/app.env"

echo "Setup done. Now run ./deploy/deploy.sh"
