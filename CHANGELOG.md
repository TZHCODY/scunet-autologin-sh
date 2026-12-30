# Changelog

## v1.1.0 (2026-12-30)

Fork 自 [The-Brotherhood-of-SCU/scunet-autologin-sh](https://github.com/The-Brotherhood-of-SCU/scunet-autologin-sh)（GPL-3.0）。

### 新增
- **OpenWrt / iStoreOS 24.10 原生 LuCI 管理界面**（`luci-app-scunet-login`）：菜单入口「服务 → SCUNET 登录」，包含 `ucode` `rpcd` 后端、ACL 权限、状态卡片（守护/在线/自启/PID/当前出口）、快捷按钮（启动/停止/重启/启禁自启/自检/RSA 自测/立即重连/清空日志）、配置表单（密码留空保持不变、界面不回传明文密码）与实时滚动日志框。
- **动态 RSA 零填充加密（`passwordEncrypt=true`）**：零 Python/Node/jq 依赖，使用 OpenSSL 实时构造 `SubjectPublicKeyInfo` DER 公钥加密 `password>mac`。
- **一键安装/卸载脚本**（`install-openwrt.sh` / `uninstall-openwrt.sh`）以及无 SDK 打包脚本 `build-ipk.py`（产出 `luci-app-scunet-login_1.1.0-1_all.ipk`）。
- **调试与自检子命令**：支持 `--check`、`--test-rsa`、`--once` 与 `daemon`。

### 修复与增强
- 同时支持 `http://` 与 `https://` 门户重定向提取（兼容 `netportal.scu.edu.cn` 与 `192.168.2.135`）。
- 按川大 ePortal 前端逻辑对 `queryString` 和 `service` 执行**双重 URL 编码**（使用 POSIX `awk` 完整实现，兼容 BusyBox）。
- 双目标连通性探测（`223.5.5.5` + `119.29.29.29`）+ 指数退避重试（`5s → 15s → 30s → 60s`）+ 强制 `--noproxy '*'`。
- 避免在单线程 `rpcd` 中调用 `ubus call rc list` 导致的死锁；改用 `fs.access` + `ps` 获取服务状态。
- 配置文件权限锁定 `0600`，日志文件自动滚动（超过 500 行保留最新 300 行），不记录密码/Cookie/Token。
