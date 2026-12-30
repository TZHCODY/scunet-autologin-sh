# SCU Campus Network Auto Login Script (with OpenWrt / iStoreOS LuCI UI)

> 本仓库 fork 自 [The-Brotherhood-of-SCU/scunet-autologin-sh](https://github.com/The-Brotherhood-of-SCU/scunet-autologin-sh)（GPL-3.0），针对四川大学锐捷 ePortal 现网做了兼容增强，并新增 **OpenWrt / iStoreOS 24.10 原生 LuCI 管理界面**（`luci-app-scunet-login`）与 `.ipk` 打包脚本。

## v1.1.0 相对上游的核心改进

- **原生 LuCI 管理界面**：安装后在后台 **「服务 → SCUNET 登录」** 可查看守护/在线/自启状态、PID 与出口，一键启停/自检/RSA 自测/手动重连，在线编辑配置并实时刷新日志（**界面不回传明文密码**）。
- **动态 RSA 零填充加密（`passwordEncrypt=true`）**：纯 POSIX `sh` + `openssl` 实时构造 DER 公钥加密 `password>mac`，无需 Python / Node / jq。
- **支持 `https://` 与双重 URL 编码**：同时匹配 `http://` 与 `https://` 门户重定向（兼容 `https://netportal.scu.edu.cn` 与 `http://192.168.2.135/`），使用 BusyBox `awk` 对 `queryString` 和 `service` 执行双重 URL 编码。
- **双目标探测 + 指数退避 + 持久化滚动日志**：默认同时探测 `223.5.5.5` 与 `119.29.29.29`；全部不可达才重连，失败按 `5s → 15s → 30s → 60s` 退避；日志落盘 `/etc/scunet-login/scunet_login.log`（`0600`，超 500 行保留 300 行），同时写入 `logread`（tag: `scunet-login`）。
- **安全加固**：强制 `--noproxy '*'`，不带多余 Cookie，配置文件权限 `0600`，日志绝不输出密码或令牌。

## 目录结构

```text
.
├── scunet_login.sh               # 增强版自动登录主脚本（POSIX sh + curl + openssl）
├── scunet_config.conf.example    # 配置模板
├── install-openwrt.sh            # OpenWrt / iStoreOS 一键安装脚本（含 LuCI UI）
├── uninstall-openwrt.sh          # 一键卸载脚本
├── build-ipk.py                  # 无需 SDK 生成通用 noarch .ipk
├── examples/openwrt-init.d/      # procd 启动脚本
└── luci-app-scunet-login/        # 原生 LuCI 24.10 前端 + ucode rpcd 后端 + menu/acl
```

## 依赖

OpenWrt / iStoreOS 24.10：

- `curl`
- `openssl-util`（提供 `openssl` 命令）
- `luci-base` 与 `rpcd-mod-ucode`（OpenWrt / iStoreOS 24.10 默认已自带）

## 安装方式

### 方式一：安装 Release 中的 `.ipk`（推荐）

从 [Releases](https://github.com/TZHCODY/scunet-autologin-sh/releases) 下载最新 `luci-app-scunet-login_1.1.2-1_all.ipk` 并上传到路由器：

```sh
opkg install luci-app-scunet-login_1.1.2-1_all.ipk
```

### 方式二：克隆仓库一键安装

```sh
git clone https://github.com/TZHCODY/scunet-autologin-sh.git
cd scunet-autologin-sh
sh install-openwrt.sh
```

安装后刷新路由器后台，打开 **「服务 → SCUNET 登录」**：

1. 填写 **学号 / 账号**、**密码** 与 **出口运营商**（宿舍电信宽带选「中国电信」，教学区选「校园网」）；
2. 点击 **保存并应用**；
3. 点击 **状态自检** 与 **RSA 自测** 确认正常；
4. 点击 **启动** 与 **启用自启**。

*(如果路由器之前装有 `luci-app-nettask` 等其他断网重连插件，请先停用避免冲突。)*

## 命令行子命令

```sh
/etc/scunet-login/scunet_login.sh --check      # 检测在线状态与 pageInfo 公钥/加密配置
/etc/scunet-login/scunet_login.sh --test-rsa   # 测试 OpenSSL 动态 RSA 加密
/etc/scunet-login/scunet_login.sh --once       # 仅执行一次登录流程（在线时安全退出）
/etc/scunet-login/scunet_login.sh daemon       # 前台守护循环（供 procd 调用）
```

## 卸载

```sh
# 若通过脚本安装
sh uninstall-openwrt.sh

# 若通过 opkg 安装
opkg remove luci-app-scunet-login
```

配置与日志保留在 `/etc/scunet-login/`，如需彻底清除请手动删除该目录。

## 本地打包 `.ipk`

```sh
python3 build-ipk.py
# 输出：dist/luci-app-scunet-login_1.1.2-1_all.ipk
```

## 安全说明

- 配置文件 `/etc/scunet-login/scunet_config.conf` 包含校园网账号与密码，权限为 `0600`（仅 `root` 可读）。
- 请勿将真实 `.conf`、`.log` 或包含 `webvpn-token` / `JSESSIONID` 的抓包提交到任何仓库。
- 仅限本人在自有设备上使用，请遵守学校校园网使用规定。

## 开源协议

GPL-3.0，参见 [LICENSE](LICENSE)。
