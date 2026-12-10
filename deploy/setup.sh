#!/usr/bin/env bash
# One-time: provision the VM and upload this instance's settings (.env.<instance>).
# Run locally after create_vm.sh: ./deploy/setup.sh <instance>
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
banner
SSH=("${GCLOUD_SSH[@]}" --command)
SCP=("${GCLOUD_SCP[@]}")

# App settings (Stripe keys, website config, ...) for THIS instance: .env.<instance>
# (start from another server's with ./deploy/pull_env.sh <other> .env.<instance>).
ENV_FILE="${ENV_FILE:-.env.${INSTANCE}}"
[ -f "$ENV_FILE" ] || { echo "Missing ${ENV_FILE} - create this instance's production settings first (see deploy/README.md)." >&2; exit 1; }
if grep -qE "localhost|127\.0\.0\.1" "$ENV_FILE"; then
  echo "${ENV_FILE} still points at localhost:" >&2
  grep -nE "localhost|127\.0\.0\.1" "$ENV_FILE" | sed -E 's/=.*/= .../' >&2
  exit 1
fi

# Provisioning takes 15-25 min (Ruby is compiled). It runs ON the VM as a transient
# systemd service, so it keeps going if this connection drops (Wi-Fi change, laptop
# sleep). This script only follows its log and reconnects; re-running setup.sh while
# it is still running just reattaches.
UNIT="${APP_NAME}-setup"
LOG="/var/log/${UNIT}.log"
EXITF="/var/log/${UNIT}.exit"
WRAPPER=$(mktemp)
trap 'rm -f "$WRAPPER"' EXIT
cat > "$WRAPPER" <<WRAP
#!/bin/bash
bash /tmp/setup_server.sh "\$@" > ${LOG} 2>&1
echo \$? > ${EXITF}
WRAP

if "${SSH[@]}" "sudo systemctl is-active --quiet ${UNIT}" 2>/dev/null; then
  echo "Server setup is already running on the VM - following it."
else
  "${SCP[@]}" deploy/setup_server.sh "${VM_NAME}:/tmp/setup_server.sh"
  "${SCP[@]}" "$WRAPPER" "${VM_NAME}:/tmp/setup_wrapper.sh"
  # Clear leftovers of an interrupted run, then start detached
  "${SSH[@]}" "sudo pkill -f '[s]etup_server.sh'; sudo pkill -f '[r]uby-build'; sudo rm -f ${LOG} ${EXITF}; sudo systemctl reset-failed ${UNIT} 2>/dev/null; sudo systemd-run --quiet --collect --unit=${UNIT} /bin/bash /tmp/setup_wrapper.sh ${RUBY_VERSION} ${APP_NAME} ${APP_USER} ${APP_DIR} && echo 'Server setup started on the VM (safe to lose this connection; re-run setup.sh to reattach).'"
fi

SEEN=0
while :; do
  # The wrapper writes EXITF before the service ends, so "not active + no EXITF" means it died.
  if OUT=$("${SSH[@]}" "sudo tail -c +$((SEEN + 1)) ${LOG} 2>/dev/null; printf '__STATE__=%s__EXIT__=%s' \"\$(systemctl is-active ${UNIT})\" \"\$(sudo cat ${EXITF} 2>/dev/null)\"" 2>/dev/null); then
    BODY=${OUT%__STATE__=*}
    REST=${OUT##*__STATE__=}
    STATE=${REST%%__EXIT__=*}
    CODE=${REST##*__EXIT__=}
    printf '%s' "$BODY"
    SEEN=$((SEEN + $(printf '%s' "$BODY" | wc -c)))
    [ -n "$CODE" ] && break
    if [ "$STATE" != "active" ] && [ "$STATE" != "activating" ]; then
      CODE="stopped unexpectedly (service ${STATE})"; break
    fi
  else
    echo "(connection lost - retrying; setup keeps running on the VM)"
  fi
  sleep 15
done
if [ "$CODE" != "0" ]; then
  echo "Server setup FAILED (exit ${CODE}). Full log on the VM: ${LOG}" >&2
  exit 1
fi

# App settings for this instance (checked above)
"${SCP[@]}" "$ENV_FILE" "${VM_NAME}:/tmp/app.env"
"${SSH[@]}" "sudo install -o ${APP_USER} -g ${APP_USER} -m 600 /tmp/app.env ${APP_DIR}/shared/.env && rm /tmp/app.env"

echo "Setup done. Now run ./deploy/deploy.sh ${INSTANCE}"
