#!/usr/bin/env python3
"""Build an installable OpenWrt/iStoreOS noarch .ipk without OpenWrt SDK."""
import io
import os
import pathlib
import tarfile
import time

VERSION = "1.1.0-1"
PKG_NAME = "luci-app-scunet-login"
ROOT = pathlib.Path(__file__).resolve().parent
DIST = ROOT / "dist"
OUT_IPK = DIST / f"{PKG_NAME}_{VERSION}_all.ipk"

FILES = [
    ("scunet_login.sh", "etc/scunet-login/scunet_login.sh", 0o700),
    ("scunet_config.conf.example", "etc/scunet-login/scunet_config.conf", 0o600),
    ("examples/openwrt-init.d/scunet-login", "etc/init.d/scunet-login", 0o755),
    ("luci-app-scunet-login/usr/share/rpcd/ucode/scunet-login.uc", "usr/share/rpcd/ucode/scunet-login.uc", 0o644),
    ("luci-app-scunet-login/usr/share/rpcd/acl.d/luci-app-scunet-login.json", "usr/share/rpcd/acl.d/luci-app-scunet-login.json", 0o644),
    ("luci-app-scunet-login/usr/share/luci/menu.d/luci-app-scunet-login.json", "usr/share/luci/menu.d/luci-app-scunet-login.json", 0o644),
    ("luci-app-scunet-login/www/luci-static/resources/view/scunet-login.js", "www/luci-static/resources/view/scunet-login.js", 0o644),
]

CONTROL = f"""Package: {PKG_NAME}
Version: {VERSION}
Depends: curl, openssl-util, luci-base, rpcd-mod-ucode
Section: luci
Architecture: all
Maintainer: TZHCODY
License: GPL-3.0
Description: SCUNET campus network auto-login daemon (RSA zero-pad + double URL encode) with native LuCI 24.10 UI.
"""

CONFFILES = "/etc/scunet-login/scunet_config.conf\n"

POSTINST = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
chmod 700 /etc/scunet-login /etc/scunet-login/scunet_login.sh 2>/dev/null || true
chmod 600 /etc/scunet-login/scunet_config.conf 2>/dev/null || true
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/scunet-login enable >/dev/null 2>&1 || true
echo "luci-app-scunet-login installed. Configure credentials in LuCI: Services -> SCUNET 登录."
exit 0
"""

PRERM = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
/etc/init.d/scunet-login stop >/dev/null 2>&1 || true
/etc/init.d/scunet-login disable >/dev/null 2>&1 || true
exit 0
"""

POSTRM = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
exit 0
"""


def add_bytes(tf: tarfile.TarFile, name: str, data: bytes, mode: int, mtime: int):
    info = tarfile.TarInfo(name="./" + name.lstrip("./"))
    info.size = len(data)
    info.mode = mode
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = mtime
    tf.addfile(info, io.BytesIO(data))


def make_targz(entries):
    buf = io.BytesIO()
    now = int(time.time())
    with tarfile.open(fileobj=buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tf:
        for name, data, mode in entries:
            add_bytes(tf, name, data, mode, now)
    return buf.getvalue()


def main():
    DIST.mkdir(parents=True, exist_ok=True)
    control_gz = make_targz([
        ("control", CONTROL.encode("utf-8"), 0o644),
        ("conffiles", CONFFILES.encode("utf-8"), 0o644),
        ("postinst", POSTINST.encode("utf-8"), 0o755),
        ("prerm", PRERM.encode("utf-8"), 0o755),
        ("postrm", POSTRM.encode("utf-8"), 0o755),
    ])
    data_entries = []
    for src_rel, dst_rel, mode in FILES:
        data_entries.append((dst_rel, (ROOT / src_rel).read_bytes(), mode))
    data_gz = make_targz(data_entries)
    debian_bin = b"2.0\n"

    with tarfile.open(OUT_IPK, mode="w:gz", format=tarfile.GNU_FORMAT) as ipk:
        now = int(time.time())
        add_bytes(ipk, "debian-binary", debian_bin, 0o644, now)
        add_bytes(ipk, "control.tar.gz", control_gz, 0o644, now)
        add_bytes(ipk, "data.tar.gz", data_gz, 0o644, now)

    print(f"Built {OUT_IPK} ({OUT_IPK.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
