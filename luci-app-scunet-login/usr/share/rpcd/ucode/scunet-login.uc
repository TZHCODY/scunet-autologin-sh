#!/usr/bin/env ucode

'use strict';

import { access, chmod, popen, readfile, writefile } from 'fs';

const CONFIG_PATH = '/etc/scunet-login/scunet_config.conf';
const LOG_PATH = '/etc/scunet-login/scunet_login.log';
const SCRIPT_PATH = '/etc/scunet-login/scunet_login.sh';
const INIT_PATH = '/etc/init.d/scunet-login';

function exec_cmd(command) {
	let p = popen(command, 'r');
	if (p == null)
		return { code: -1, output: 'Failed to execute command' };
	let out = '';
	for (let line = p.read('line'); length(line); line = p.read('line'))
		out += line;
	let code = p.close();
	return { code: code, output: rtrim(out) };
}

function strip_quotes(v) {
	v = trim(v ?? '');
	if (length(v) >= 2) {
		let first = substr(v, 0, 1);
		let last = substr(v, -1, 1);
		if ((first == '"' && last == '"') || (first == "'" && last == "'"))
			return substr(v, 1, length(v) - 2);
	}
	return v;
}

function read_config() {
	let cfg = {
		MAIN_URL: 'http://192.168.2.135/',
		PORTAL_URL: 'https://netportal.scu.edu.cn/',
		USERID: '',
		PASSWORD: '',
		SERVICE: 'CHINATELECOM',
		PING_HOSTS: '223.5.5.5 119.29.29.29',
		PING_ATTEMPTS: '3',
		PING_TIMEOUT: '2',
		PING_INTERVAL: '2',
		CHECK_INTERVAL: '5',
		HEALTHY_LOG_INTERVAL: '300',
		MAX_ATTEMPTS_ALLOWED: '0'
	};
	let raw = readfile(CONFIG_PATH);
	if (raw == null)
		return cfg;
	for (let line in split(raw, '\n')) {
		let t = trim(line);
		if (t == '' || substr(t, 0, 1) == '#')
			continue;
		let eq = index(t, '=');
		if (eq < 1)
			continue;
		let k = trim(substr(t, 0, eq));
		let v = strip_quotes(substr(t, eq + 1));
		if (k == 'PING_HOST')
			k = 'PING_HOSTS';
		if (exists(cfg, k))
			cfg[k] = v;
	}
	return cfg;
}

function clean_value(v) {
	let s = trim('' + (v ?? ''));
	s = replace(s, '\n', '');
	s = replace(s, '\r', '');
	s = replace(s, '"', '');
	return s;
}

function parse_int_str(v, fallback, min_v, max_v) {
	let s = clean_value(v);
	if (!match(s, /^[0-9]+$/))
		return '' + fallback;
	let n = int(s);
	if (n < min_v) n = min_v;
	if (n > max_v) n = max_v;
	return '' + n;
}

function get_service_state() {
	// Never call `ubus call rc list` inside rpcd (single-threaded deadlock!).
	let enabled = !!access('/etc/rc.d/S95scunet-login');
	let running = false;
	let pid = null;
	let r = exec_cmd("ps | grep '[s]cunet_login.sh daemon' | awk '{print $1}' | head -n 1");
	if (r.code == 0 && match(r.output, /^[0-9]+$/)) {
		running = true;
		pid = int(r.output);
	}
	return { enabled: enabled, running: running, pid: pid };
}

function get_online_state(ping_hosts) {
	let hosts = split(trim(ping_hosts || '223.5.5.5 119.29.29.29'), /\s+/);
	for (let h in hosts) {
		if (!match(h, /^[A-Za-z0-9._-]+$/))
			continue;
		let r = exec_cmd(`ping -c 1 -W 1 ${h} >/dev/null 2>&1`);
		if (r.code == 0)
			return true;
	}
	return false;
}

function get_log_tail(max_lines) {
	let raw = readfile(LOG_PATH);
	if (raw == null || raw == '')
		return '';
	let lines = split(rtrim(raw), '\n');
	let n = max_lines || 80;
	if (length(lines) <= n)
		return join('\n', lines);
	return join('\n', slice(lines, length(lines) - n));
}

const methods = {};

methods.get_status = {
	call: function() {
		let cfg = read_config();
		let svc = get_service_state();
		let online = get_online_state(cfg.PING_HOSTS);
		let log_tail = get_log_tail(80);
		let lines = log_tail != '' ? split(log_tail, '\n') : [];
		let last_log = length(lines) > 0 ? lines[length(lines) - 1] : '';

		return {
			running: svc.running,
			enabled: svc.enabled,
			pid: svc.pid,
			online: online,
			last_log: last_log,
			log_tail: log_tail,
			config: {
				main_url: cfg.MAIN_URL,
				portal_url: cfg.PORTAL_URL,
				userid: cfg.USERID,
				has_password: length(cfg.PASSWORD) > 0,
				service: cfg.SERVICE,
				ping_hosts: cfg.PING_HOSTS,
				ping_attempts: cfg.PING_ATTEMPTS,
				ping_timeout: cfg.PING_TIMEOUT,
				ping_interval: cfg.PING_INTERVAL,
				check_interval: cfg.CHECK_INTERVAL,
				healthy_log_interval: cfg.HEALTHY_LOG_INTERVAL,
				max_attempts_allowed: cfg.MAX_ATTEMPTS_ALLOWED
			}
		};
	}
};

methods.get_logs = {
	args: { lines: 80 },
	call: function(req) {
		let n = int(req.args?.lines ?? 80);
		if (n < 10) n = 10;
		if (n > 300) n = 300;
		return { log_tail: get_log_tail(n) };
	}
};

methods.save_config = {
	args: {
		main_url: 'main_url',
		portal_url: 'portal_url',
		userid: 'userid',
		password: 'password',
		service: 'service',
		ping_hosts: 'ping_hosts',
		ping_attempts: 'ping_attempts',
		ping_timeout: 'ping_timeout',
		check_interval: 'check_interval',
		healthy_log_interval: 'healthy_log_interval',
		max_attempts_allowed: 'max_attempts_allowed'
	},
	call: function(req) {
		let args = req.args || {};
		let cur = read_config();

		let allowed_services = [ 'CHINATELECOM', 'CHINAMOBILE', 'CHINAUNICOM', 'EDUNET' ];
		let svc = clean_value(args.service ?? cur.SERVICE);
		if (index(allowed_services, svc) < 0)
			return { ok: false, message: '不支持的出口选项: ' + svc };

		let main_url = clean_value(args.main_url ?? cur.MAIN_URL);
		let portal_url = clean_value(args.portal_url ?? cur.PORTAL_URL);
		if (!match(main_url, /^https?:\/\/[A-Za-z0-9._:\/-]+$/))
			return { ok: false, message: 'MAIN_URL 格式不合法' };
		if (!match(portal_url, /^https?:\/\/[A-Za-z0-9._:\/-]+$/))
			return { ok: false, message: 'PORTAL_URL 格式不合法' };

		let userid = clean_value(args.userid ?? cur.USERID);
		if (userid == '')
			return { ok: false, message: '学号 / 账号不能为空' };

		let new_pw = clean_value(args.password ?? '');
		let final_pw = new_pw != '' ? new_pw : cur.PASSWORD;
		if (final_pw == '')
			return { ok: false, message: '密码不能为空' };

		let ping_hosts = clean_value(args.ping_hosts ?? cur.PING_HOSTS);
		if (!match(ping_hosts, /^[A-Za-z0-9._ -]+$/))
			return { ok: false, message: '探测目标格式不合法' };

		let content =
			'# SCUNET auto-login configuration (mode 0600, root only)\n' +
			`MAIN_URL="${main_url}"\n` +
			`PORTAL_URL="${portal_url}"\n` +
			`USERID="${userid}"\n` +
			`PASSWORD="${final_pw}"\n` +
			`SERVICE="${svc}"\n` +
			`PING_HOSTS="${ping_hosts}"\n` +
			`PING_ATTEMPTS=${parse_int_str(args.ping_attempts, cur.PING_ATTEMPTS, 1, 20)}\n` +
			`PING_TIMEOUT=${parse_int_str(args.ping_timeout, cur.PING_TIMEOUT, 1, 10)}\n` +
			`PING_INTERVAL=${parse_int_str(cur.PING_INTERVAL, 2, 1, 10)}\n` +
			`CHECK_INTERVAL=${parse_int_str(args.check_interval, cur.CHECK_INTERVAL, 2, 300)}\n` +
			`HEALTHY_LOG_INTERVAL=${parse_int_str(args.healthy_log_interval, cur.HEALTHY_LOG_INTERVAL, 0, 86400)}\n` +
			`MAX_ATTEMPTS_ALLOWED=${parse_int_str(args.max_attempts_allowed, cur.MAX_ATTEMPTS_ALLOWED, 0, 100)}\n`;

		let ok = writefile(CONFIG_PATH, content);
		if (ok == null || ok === false)
			return { ok: false, message: '写入配置文件失败' };
		chmod(CONFIG_PATH, 0o600);

		let state = get_service_state();
		if (state.running)
			exec_cmd(`${INIT_PATH} restart >/dev/null 2>&1`);

		return {
			ok: true,
			restarted: state.running,
			password_updated: new_pw != '',
			message: state.running ? '配置已保存并重启服务。' : '配置已保存。'
		};
	}
};

methods.service_action = {
	args: { action: 'action' },
	call: function(req) {
		let action = clean_value(req.args?.action ?? '');
		let cmd_map = {
			start: `${INIT_PATH} start >/dev/null 2>&1`,
			stop: `${INIT_PATH} stop >/dev/null 2>&1`,
			restart: `${INIT_PATH} restart >/dev/null 2>&1`,
			enable: `${INIT_PATH} enable >/dev/null 2>&1`,
			disable: `${INIT_PATH} disable >/dev/null 2>&1`,
			check: `${SCRIPT_PATH} --check 2>&1`,
			test_rsa: `${SCRIPT_PATH} --test-rsa 2>&1`,
			login_once: `${SCRIPT_PATH} --once 2>&1`,
			clear_log: `: > ${LOG_PATH} && chmod 600 ${LOG_PATH} 2>&1`
		};
		if (!exists(cmd_map, action))
			return { ok: false, code: -1, output: '不支持的操作: ' + action };

		let r = exec_cmd(cmd_map[action]);
		return {
			ok: r.code == 0 || (action == 'login_once' && r.code == 2),
			code: r.code,
			output: r.output
		};
	}
};

return { 'scunet-login': methods };

