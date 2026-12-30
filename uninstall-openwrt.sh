#!/bin/sh
set -e

/etc/init.d/scunet-login stop 2>/dev/null || true
/etc/init.d/scunet-login disable 2>/dev/null || true
rm -f /etc/init.d/scunet-login \
      /usr/share/rpcd/ucode/scunet-login.uc \
      /usr/share/rpcd/acl.d/luci-app-scunet-login.json \
      /usr/share/luci/menu.d/luci-app-scunet-login.json \
      /www/luci-static/resources/view/scunet-login.js
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
/etc/init.d/rpcd restart 2>/dev/null || true
echo "Uninstalled UI and service. Config/logs retained in /etc/scunet-login/ (remove manually if not needed)."
