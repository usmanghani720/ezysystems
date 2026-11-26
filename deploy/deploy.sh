#!/usr/bin/env bash
# Deploy to the VM. Run locally: ./deploy/deploy.sh
# Ships tracked files from the working tree (uncommitted edits included).
set -euo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh
SSH="gcloud compute ssh ${VM_NAME} --project=${PROJECT} --zone=${ZONE} --command"
SCP="gcloud compute scp --project=${PROJECT} --zone=${ZONE}"

# Tracked files only (.env and other ignored files never ship). Uncommitted edits to
# tracked files are included via a temporary stash commit; untracked files are not.
TREE=$(git stash create)
REV=$(git rev-parse --short HEAD)${TREE:+-dirty}
TREE=${TREE:-HEAD}
RELEASE=$(date +%Y%m%d%H%M%S)
TARBALL="/tmp/${APP_NAME}-${REV}.tar.gz"
git archive --format=tar.gz -o "$TARBALL" "$TREE"
$SCP "$TARBALL" deploy/puma.service deploy/nginx.conf "${VM_NAME}:/tmp/"
rm -f "$TARBALL"

$SSH "sudo bash -s" <<EOF
set -euo pipefail
R=${APP_DIR}/releases/${RELEASE}
install -d -o ${APP_USER} -g ${APP_USER} \$R
tar -xzf /tmp/$(basename "$TARBALL") -C \$R && rm /tmp/$(basename "$TARBALL")
echo ${REV} > \$R/REVISION
rm -rf \$R/log \$R/tmp \$R/storage
ln -s ${APP_DIR}/shared/log \$R/log
ln -s ${APP_DIR}/shared/tmp \$R/tmp
ln -s ${APP_DIR}/shared/storage \$R/storage
ln -s ${APP_DIR}/shared/.env \$R/.env
chown -R ${APP_USER}:${APP_USER} \$R

sudo -u ${APP_USER} -H bash -l <<'APP'
set -euo pipefail
set -a; source ${APP_DIR}/shared/.env.server; set +a
cd ${APP_DIR}/releases/${RELEASE}
bundle config set --local deployment true
bundle config set --local without "development test"
bundle config set --local path ${APP_DIR}/shared/bundle
bundle install --jobs 2
bundle exec rails assets:precompile
bundle exec rails db:migrate
APP

ln -sfn \$R ${APP_DIR}/current

install -m 644 /tmp/puma.service /etc/systemd/system/${APP_NAME}-puma.service
# Install the nginx site only once: certbot edits it in place to add HTTPS.
# To push nginx.conf changes later, delete the site file on the VM and re-run certbot.
[ -f /etc/nginx/sites-available/${APP_NAME} ] || install -m 644 /tmp/nginx.conf /etc/nginx/sites-available/${APP_NAME}
rm -f /tmp/nginx.conf
ln -sfn /etc/nginx/sites-available/${APP_NAME} /etc/nginx/sites-enabled/${APP_NAME}
rm -f /etc/nginx/sites-enabled/default
systemctl daemon-reload
systemctl enable ${APP_NAME}-puma >/dev/null
systemctl restart ${APP_NAME}-puma
nginx -t && systemctl reload nginx

# Cron jobs from config/schedule.rb (whenever). ENABLE_CRON=0 removes them
# (use on replicas so the daily billing job never runs twice).
sudo -u ${APP_USER} -H bash -l <<'APP'
set -euo pipefail
cd ${APP_DIR}/current
if [ "${ENABLE_CRON}" = "1" ]; then
  bundle exec whenever --update-crontab ${APP_NAME} --set "environment=production&path=${APP_DIR}/current"
else
  bundle exec whenever --clear-crontab ${APP_NAME}
fi
APP

# Keep the last 5 releases
ls -1dt ${APP_DIR}/releases/* | tail -n +6 | xargs -r rm -rf
EOF

echo "Deployed ${REV} (release ${RELEASE})"
