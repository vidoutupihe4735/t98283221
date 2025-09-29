#!/usr/bin/env bash
set -euo pipefail

# install_nginx_check.sh
# One-shot installer: builds nginx with nginx_upstream_check_module and installs to /opt/nginx-check
# Usage: save as install_nginx_check.sh and run: sudo bash install_nginx_check.sh

# ------- Configuration -------
NGINX_VER="1.24.0"
PREFIX="/opt/nginx-check"
SRC_DIR="/usr/local/src"
NGINX_SRC="$SRC_DIR/nginx-$NGINX_VER"
MODULE_REPO="https://github.com/yaoweibin/nginx_upstream_check_module.git"
MODULE_DIR="$SRC_DIR/nginx_upstream_check_module"
MAKEFLAGS="-j$(nproc)"
SYSTEMD_UNIT="/etc/systemd/system/nginx-check.service"

# ------- Prepare system and sources -------
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y build-essential libpcre3 libpcre3-dev zlib1g zlib1g-dev libssl-dev wget git ca-certificates

mkdir -p "$SRC_DIR"
cd "$SRC_DIR"

# Download nginx source if missing
if [ ! -f "$SRC_DIR/nginx-${NGINX_VER}.tar.gz" ]; then
  wget -q "https://nginx.org/download/nginx-${NGINX_VER}.tar.gz"
fi

# Extract nginx source
if [ -d "$NGINX_SRC" ]; then
  echo "Removing existing source directory $NGINX_SRC"
  rm -rf "$NGINX_SRC"
fi
tar xzf "nginx-${NGINX_VER}.tar.gz"

# Clone or update upstream_check_module
if [ -d "$MODULE_DIR" ]; then
  echo "Updating existing module repo in $MODULE_DIR"
  cd "$MODULE_DIR"
  git fetch --all --prune
  git reset --hard origin/HEAD
else
  git clone --depth 1 "$MODULE_REPO" "$MODULE_DIR"
fi

# ------- Configure, build, install -------
cd "$NGINX_SRC"

# Create logs and conf dirs in prefix to ensure permissions post install
mkdir -p "$PREFIX"/{conf,logs,html}
chown -R root:root "$PREFIX"

./configure \
  --prefix="$PREFIX" \
  --with-http_ssl_module \
  --with-http_v2_module \
  --with-stream \
  --with-stream_ssl_module \
  --with-threads \
  --add-module="$MODULE_DIR"

make $MAKEFLAGS
make install

# ------- Systemd unit -------
cat > "$SYSTEMD_UNIT" <<'EOF'
[Unit]
Description=NGINX Check custom build
After=network.target

[Service]
Type=forking
ExecStart=/opt/nginx-check/sbin/nginx
ExecReload=/opt/nginx-check/sbin/nginx -s reload
ExecStop=/opt/nginx-check/sbin/nginx -s quit
PIDFile=/opt/nginx-check/logs/nginx.pid
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now nginx-check

# ------- Verification output -------
/opt/nginx-check/sbin/nginx -v || true
/opt/nginx-check/sbin/nginx -t -c /opt/nginx-check/conf/nginx.conf || true
systemctl status --no-pager nginx-check || true
ls -l /opt/nginx-check/conf/nginx.conf || true

echo "Install complete. Default prefix: $PREFIX. Service name: nginx-check."
