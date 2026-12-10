#!/usr/bin/env bash
# Deploy to one instance, or to every instance in deploy/instances/:
#   ./deploy/deploy.sh <instance>      e.g. ./deploy/deploy.sh bizeross
#   ./deploy/deploy.sh all
# Ships tracked files from the working tree (uncommitted edits included).
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${1:-}" = "all" ]; then
  for f in deploy/instances/*.env; do
    name=$(basename "$f" .env); [[ $name == _* ]] && continue
    "$0" "$name" || { echo "Deploy to ${name} failed - stopping (later instances not deployed)." >&2; exit 1; }
  done
  exit 0
fi

source deploy/config.sh "${1:-}"
banner

# New files that were never `git add`ed would silently be left out of the release.
UNTRACKED=$(git ls-files --others --exclude-standard -- app config db lib public Gemfile Gemfile.lock)
if [ -n "$UNTRACKED" ] && [ -z "${ALLOW_UNTRACKED:-}" ]; then
  echo "These files are not tracked by git and would NOT be deployed:" >&2
  echo "$UNTRACKED" | sed 's/^/  /' >&2
  echo "git add them (or set ALLOW_UNTRACKED=1 to deploy without them)." >&2
  exit 1
fi

# Tracked files only (.env and other ignored files never ship). Uncommitted edits to
# tracked files are included via a temporary stash commit.
TREE=$(git stash create)
REV=$(git rev-parse --short HEAD)${TREE:+-dirty}
TREE=${TREE:-HEAD}
RELEASE=$(date +%Y%m%d%H%M%S)
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
TARBALL="${APP_NAME}-${REV}.tar.gz"
git archive --format=tar.gz -o "${STAGE}/${TARBALL}" "$TREE"
cp deploy/puma.service "${STAGE}/"
sed "s/__SERVER_NAMES__/${SERVER_NAMES}/" deploy/nginx.conf > "${STAGE}/nginx.conf"
"${GCLOUD_SCP[@]}" "${STAGE}/${TARBALL}" "${STAGE}/puma.service" "${STAGE}/nginx.conf" "${VM_NAME}:/tmp/"

"${GCLOUD_SSH[@]}" --command "sudo bash -s" <<EOF
set -euo pipefail
R=${APP_DIR}/releases/${RELEASE}
install -d -o ${APP_USER} -g ${APP_USER} \$R
tar -xzf /tmp/${TARBALL} -C \$R && rm /tmp/${TARBALL}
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

echo "Deployed ${REV} to ${INSTANCE} (release ${RELEASE})"
