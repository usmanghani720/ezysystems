#!/usr/bin/env bash
# One-time server provisioning. Runs ON the VM as root (setup.sh copies and runs it).
# Usage: sudo bash setup_server.sh <ruby_version> <app_name> <app_user> <app_dir>
set -euo pipefail
RUBY_VERSION="$1"; APP_NAME="$2"; APP_USER="$3"; APP_DIR="$4"
export DEBIAN_FRONTEND=noninteractive

# 2 GB swap so bundle install / asset compile don't OOM on a small VM
if [ ! -f /swapfile ]; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

apt-get update
apt-get install -y git curl build-essential libssl-dev libreadline-dev zlib1g-dev \
  libyaml-dev libffi-dev libgdbm-dev libpq-dev nodejs nginx postgresql postgresql-contrib \
  cron ufw

# App user
id "$APP_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$APP_USER"

# rbenv + Ruby for the app user
sudo -iu "$APP_USER" bash <<EOF
set -e
[ -d ~/.rbenv ] || git clone https://github.com/rbenv/rbenv.git ~/.rbenv
[ -d ~/.rbenv/plugins/ruby-build ] || git clone https://github.com/rbenv/ruby-build.git ~/.rbenv/plugins/ruby-build
git -C ~/.rbenv/plugins/ruby-build pull -q
grep -q 'rbenv init' ~/.bashrc || { echo 'export PATH="\$HOME/.rbenv/bin:\$PATH"'; echo 'eval "\$(rbenv init - bash)"'; } | tee -a ~/.bashrc >> ~/.profile
export PATH="\$HOME/.rbenv/bin:\$PATH"; eval "\$(rbenv init - bash)"
# Rebuild if a previous run was interrupted and left a broken install
\$HOME/.rbenv/versions/$RUBY_VERSION/bin/ruby -v >/dev/null 2>&1 || MAKE_OPTS=-j2 rbenv install --force "$RUBY_VERSION"
rbenv global "$RUBY_VERSION"
gem install bundler -v 2.5.3 --no-document
EOF

# Postgres role + database (password stored in shared/.env.server)
mkdir -p "$APP_DIR"/{releases,shared/{log,tmp/pids,tmp/sockets,storage,public/uploads}}
if [ ! -f "$APP_DIR/shared/.env.server" ]; then
  DB_PASS=$(openssl rand -hex 24)
  sudo -u postgres psql -tc "SELECT 1 FROM pg_roles WHERE rolname='$APP_NAME'" | grep -q 1 || \
    sudo -u postgres psql -c "CREATE ROLE $APP_NAME LOGIN PASSWORD '$DB_PASS'"
  sudo -u postgres psql -c "ALTER ROLE $APP_NAME PASSWORD '$DB_PASS'"
  sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname='${APP_NAME}_production'" | grep -q 1 || \
    sudo -u postgres createdb -O "$APP_NAME" "${APP_NAME}_production"
  cat > "$APP_DIR/shared/.env.server" <<EOF
RAILS_ENV=production
RACK_ENV=production
DATABASE_URL=postgres://${APP_NAME}:${DB_PASS}@localhost/${APP_NAME}_production
SECRET_KEY_BASE=$(openssl rand -hex 64)
RAILS_SERVE_STATIC_FILES=1
RAILS_LOG_TO_STDOUT=1
EOF
fi
chown -R "$APP_USER:$APP_USER" "$APP_DIR"
chmod 600 "$APP_DIR/shared/.env.server"

# Every login shell of the app user (ssh, cron jobs from whenever) gets the server env
PROFILE="/home/$APP_USER/.profile"
grep -q '.env.server' "$PROFILE" || \
  echo "set -a; . $APP_DIR/shared/.env.server; set +a" >> "$PROFILE"

# Firewall (GCP firewall also applies; this is defense in depth)
ufw allow OpenSSH && ufw allow 'Nginx Full' && ufw --force enable

# systemd + nginx configs are installed by deploy.sh (they live in the repo)
echo "Server provisioned."
