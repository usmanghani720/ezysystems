#!/usr/bin/env bash
# Update the Stripe keys in production's shared/.env and restart Puma.
# Run locally:  ./deploy/update_stripe_keys.sh
# Values come from env vars STRIPE_SECRET_KEY / STRIPE_PUBLISHABLE_KEY / STRIPE_CLIENT_ID
# (and optionally STRIPE_WEBHOOK_SECRET); anything not set is prompted for.
# Keys are sent over stdin, never on a command line. A timestamped backup of .env is kept.
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh

ask() { # ask VAR "prompt" [optional]
  local var=$1 prompt=$2 optional=${3:-}
  if [ -z "${!var:-}" ]; then
    read -rsp "$prompt${optional:+ (Enter to keep current)}: " "$var"; echo
  fi
  if [ -z "${!var:-}" ] && [ -z "$optional" ]; then echo "$var is required" >&2; exit 1; fi
}
ask STRIPE_SECRET_KEY      "Stripe secret key (sk_live_...)"
ask STRIPE_PUBLISHABLE_KEY "Stripe publishable key (pk_live_...)"
ask STRIPE_CLIENT_ID       "Stripe Connect client ID (ca_...)"
ask STRIPE_WEBHOOK_SECRET  "Stripe webhook signing secret (whsec_...)" optional

check() { [[ "${!1}" =~ ^$2[A-Za-z0-9_]+$ ]] || { echo "$1 doesn't look right (expected $2...)" >&2; exit 1; }; }
check STRIPE_SECRET_KEY      sk_live_
check STRIPE_PUBLISHABLE_KEY pk_live_
check STRIPE_CLIENT_ID       ca_
[ -z "${STRIPE_WEBHOOK_SECRET:-}" ] || check STRIPE_WEBHOOK_SECRET whsec_

gcloud compute ssh "${VM_NAME}" --project="${PROJECT}" --zone="${ZONE}" --command "sudo bash -s" <<EOF
set -euo pipefail
ENV_FILE=${APP_DIR}/shared/.env
sudo -u ${APP_USER} cp -p "\$ENV_FILE" "\$ENV_FILE.bak.\$(date +%Y%m%d%H%M%S)"
set_key() {
  if grep -qE "^\$1[[:space:]]*=" "\$ENV_FILE"; then
    sudo -u ${APP_USER} sed -i -E "s|^\$1[[:space:]]*=.*|\$1=\$2|" "\$ENV_FILE"
  else
    [ -z "\$(tail -c1 "\$ENV_FILE")" ] || echo | sudo -u ${APP_USER} tee -a "\$ENV_FILE" >/dev/null
    echo "\$1=\$2" | sudo -u ${APP_USER} tee -a "\$ENV_FILE" >/dev/null
  fi
}
set_key STRIPE_SECRET_KEY      '${STRIPE_SECRET_KEY}'
set_key STRIPE_PUBLISHABLE_KEY '${STRIPE_PUBLISHABLE_KEY}'
set_key STRIPE_CLIENT_ID       '${STRIPE_CLIENT_ID}'
[ -z '${STRIPE_WEBHOOK_SECRET:-}' ] || set_key STRIPE_WEBHOOK_SECRET '${STRIPE_WEBHOOK_SECRET:-}'

systemctl restart ${APP_NAME}-puma
sleep 8
systemctl is-active ${APP_NAME}-puma
echo "Now in \$ENV_FILE:"
grep -E "^STRIPE_" "\$ENV_FILE" | sed -E 's/(=[[:space:]]*.{12}).*/\1.../'
echo "HTTP status from app: \$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:3000/)"
EOF
