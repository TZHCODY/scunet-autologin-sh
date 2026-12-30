# Changelog

## v1.1.2 (2026-12-30)

### 修复
- **修复 `http://netportal.scu.edu.cn/` 302 导致重连失败（重大修复）**：川大 `http://netportal.scu.edu.cn/eportal/InterFace.do?method=pageInfo` 与 `method=login` 均强制返回 `302 -> https://`。现自动将 `http://netportal.scu.edu.cn/` 升级为 `https://netportal.scu.edu.cn/` 再发 POST（同步更新 `Origin` / `Referer`）。
- **禁止 `pageInfo` 异常时静默降级为明文密码（安全加固）**：只有 `pageInfo` 明确返回 `"passwordEncrypt":"false"` 时才允许明文提交；若返回空/HTML/302 导致无法读取 `passwordEncrypt`，自动回退 `PORTAL_URL` 重试，仍失败则拒绝明文提交并记录脱敏诊断日志。
- **补充登录失败诊断**：`Login failed` 日志在 `302`/无 JSON 字段时附带脱敏 `loc` 与响应体摘要。

## v1.1.1 (2026-12-30)

### 改进
- **新增脱敏探测诊断日志**：`follow_probe` / `discover_login_url` 未发现登录重定向时，自动记录每个探针的 `HTTP 状态码`、`curl_rc`、`Location`（如 `redirectortosuccess.jsp`）与响应体摘要（自动脱敏 `mac`、`wlanuserip`、`nasip`、`userIndex`、`JSESSIONID`、`token`、`password` 等字段）。
- **增强重定向匹配**：`extract_index_url` 兼容无 `/eportal/` 前缀但含 `wlanuserip=` 的 `index.jsp` 跳转；明确区分“网关报告已在线（`rc=2`）”与“未发现登录页/网络不可达（`rc=1`）”。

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
