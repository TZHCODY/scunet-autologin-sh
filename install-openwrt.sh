#!/bin/sh
set -e

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="/etc/scunet-login"

echo "[1/4] Installing scunet-login script and procd service..."
mkdir -p "$APP_DIR"
chmod 700 "$APP_DIR"
cp "$REPO_DIR/scunet_login.sh" "$APP_DIR/scunet_login.sh"
chmod 700 "$APP_DIR/scunet_login.sh"

if [ ! -f "$APP_DIR/scunet_config.conf" ]; then
    cp "$REPO_DIR/scunet_config.conf.example" "$APP_DIR/scunet_config.conf"
    chmod 600 "$APP_DIR/scunet_config.conf"
    echo "    Created default config at $APP_DIR/scunet_config.conf (please edit USERID/PASSWORD/SERVICE or set via LuCI UI)."
else
    echo "    Keeping existing $APP_DIR/scunet_config.conf."
fi

cp "$REPO_DIR/examples/openwrt-init.d/scunet-login" /etc/init.d/scunet-login
chmod 755 /etc/init.d/scunet-login

echo "[2/4] Installing LuCI UI (OpenWrt 24.10 / iStoreOS ucode rpcd)..."
mkdir -p /usr/share/rpcd/ucode /usr/share/rpcd/acl.d /usr/share/luci/menu.d /www/luci-static/resources/view
cp "$REPO_DIR/luci-app-scunet-login/usr/share/rpcd/ucode/scunet-login.uc" /usr/share/rpcd/ucode/scunet-login.uc
cp "$REPO_DIR/luci-app-scunet-login/usr/share/rpcd/acl.d/luci-app-scunet-login.json" /usr/share/rpcd/acl.d/luci-app-scunet-login.json
cp "$REPO_DIR/luci-app-scunet-login/usr/share/luci/menu.d/luci-app-scunet-login.json" /usr/share/luci/menu.d/luci-app-scunet-login.json
cp "$REPO_DIR/luci-app-scunet-login/www/luci-static/resources/view/scunet-login.js" /www/luci-static/resources/view/scunet-login.js
chmod 644 /usr/share/rpcd/ucode/scunet-login.uc \
          /usr/share/rpcd/acl.d/luci-app-scunet-login.json \
          /usr/share/luci/menu.d/luci-app-scunet-login.json \
          /www/luci-static/resources/view/scunet-login.js

echo "[3/4] Clearing LuCI cache and reloading rpcd..."
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
/etc/init.d/rpcd restart

echo "[4/4] Enabling scunet-login service..."
/etc/init.d/scunet-login enable
echo "Done! Configure credentials in LuCI: Services -> SCUNET 登录, then start the service."
