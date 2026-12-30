
'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

var callGetStatus = rpc.declare({
	object: 'scunet-login',
	method: 'get_status'
});

var callGetLogs = rpc.declare({
	object: 'scunet-login',
	method: 'get_logs',
	params: [ 'lines' ]
});

var callSaveConfig = rpc.declare({
	object: 'scunet-login',
	method: 'save_config',
	params: [
		'main_url', 'portal_url', 'userid', 'password', 'service',
		'ping_hosts', 'ping_attempts', 'ping_timeout',
		'check_interval', 'healthy_log_interval', 'max_attempts_allowed'
	]
});

var callServiceAction = rpc.declare({
	object: 'scunet-login',
	method: 'service_action',
	params: [ 'action' ]
});

function badge(text, ok) {
	return E('span', {
		style: 'display:inline-block;padding:2px 8px;border-radius:10px;font-size:12px;font-weight:600;color:#fff;background:' +
			(ok ? '#2b9348' : '#c1121f') + ';'
	}, text);
}

function exitLabel(code) {
	var map = {
		CHINATELECOM: '中国电信（电信出口）',
		CHINAMOBILE: '中国移动（移动出口）',
		CHINAUNICOM: '中国联通（联通出口）',
		EDUNET: '校园网（教育网 internet）'
	};
	return map[code] || code || '-';
}

return view.extend({
	load: function() {
		return L.resolveDefault(callGetStatus(), null);
	},

	updateStatusUI: function(data) {
		if (!data) return;
		var runningEl = document.getElementById('scu_running_badge');
		var onlineEl = document.getElementById('scu_online_badge');
		var enabledEl = document.getElementById('scu_enabled_badge');
		var pidEl = document.getElementById('scu_pid');
		var exitEl = document.getElementById('scu_exit');
		var logEl = document.getElementById('scu_log_box');
		var pwHint = document.getElementById('scu_pw_hint');

		if (runningEl) runningEl.replaceChildren(badge(data.running ? '运行中' : '已停止', !!data.running));
		if (onlineEl) onlineEl.replaceChildren(badge(data.online ? '在线' : '离线', !!data.online));
		if (enabledEl) enabledEl.replaceChildren(badge(data.enabled ? '开机自启' : '未自启', !!data.enabled));
		if (pidEl) pidEl.textContent = data.pid ? String(data.pid) : '-';
		if (exitEl && data.config) exitEl.textContent = exitLabel(data.config.service);
		if (pwHint && data.config) {
			pwHint.textContent = data.config.has_password
				? '已保存密码（留空表示保持原密码不变）'
				: '尚未设置密码，请填写';
		}
		if (logEl) {
			logEl.textContent = data.log_tail || '(暂无日志)';
			logEl.scrollTop = logEl.scrollHeight;
		}
	},

	doAction: function(action, label, btn) {
		var self = this;
		if (btn) btn.disabled = true;
		return callServiceAction(action).then(function(res) {
			var msg = (res && res.output) ? res.output : (res && res.ok ? '执行成功' : '执行失败');
			ui.addNotification(null, E('div', {}, [
				E('strong', {}, label + '：'),
				E('pre', { style: 'white-space:pre-wrap;margin:6px 0 0;font-size:12px;' }, msg)
			]), (res && res.ok) ? 'info' : 'warning');
			return callGetStatus().then(function(st) { self.updateStatusUI(st); });
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, label + ' 失败：' + (err.message || err)), 'error');
		}).finally(function() {
			if (btn) btn.disabled = false;
		});
	},

	render: function(initial) {
		var self = this;
		var cfg = (initial && initial.config) || {};

		var statusTable = E('div', { 'class': 'table', style: 'margin-bottom:12px;' }, [
			E('div', { 'class': 'tr' }, [
				E('div', { 'class': 'td left', style: 'width:180px;' }, '守护进程'),
				E('div', { 'class': 'td left', id: 'scu_running_badge' }, '-')
			]),
			E('div', { 'class': 'tr' }, [
				E('div', { 'class': 'td left' }, '网络连通性'),
				E('div', { 'class': 'td left', id: 'scu_online_badge' }, '-')
			]),
			E('div', { 'class': 'tr' }, [
				E('div', { 'class': 'td left' }, '开机自启'),
				E('div', { 'class': 'td left', id: 'scu_enabled_badge' }, '-')
			]),
			E('div', { 'class': 'tr' }, [
				E('div', { 'class': 'td left' }, 'PID / 当前出口'),
				E('div', { 'class': 'td left' }, [
					E('span', { id: 'scu_pid' }, '-'),
					E('span', {}, '  /  '),
					E('span', { id: 'scu_exit' }, '-')
				])
			])
		]);

		function mkBtn(text, action, cls) {
			var b = E('button', {
				'class': 'cbi-button ' + (cls || 'cbi-button-action'),
				style: 'margin:0 6px 6px 0;',
				click: function() { self.doAction(action, text, b); }
			}, text);
			return b;
		}

		var actionsBar = E('div', { style: 'margin:8px 0 4px;' }, [
			mkBtn('启动', 'start', 'cbi-button-apply'),
			mkBtn('重启', 'restart', 'cbi-button-action'),
			mkBtn('停止', 'stop', 'cbi-button-reset'),
			mkBtn('启用自启', 'enable', 'cbi-button-neutral'),
			mkBtn('禁用自启', 'disable', 'cbi-button-neutral'),
			mkBtn('状态自检', 'check', 'cbi-button-action'),
			mkBtn('RSA 自测', 'test_rsa', 'cbi-button-action'),
			mkBtn('立即重连', 'login_once', 'cbi-button-apply'),
			mkBtn('清空日志', 'clear_log', 'cbi-button-negative')
		]);

		var inpUser = E('input', { type: 'text', 'class': 'cbi-input-text', value: cfg.userid || '', placeholder: '学号 / 上网账号' });
		var inpPass = E('input', { type: 'password', 'class': 'cbi-input-text', value: '', placeholder: '留空则保持原密码不变', autocomplete: 'new-password' });
		var selExit = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { value: 'CHINATELECOM', selected: cfg.service === 'CHINATELECOM' || !cfg.service ? '' : null }, '中国电信（电信出口）'),
			E('option', { value: 'CHINAMOBILE', selected: cfg.service === 'CHINAMOBILE' ? '' : null }, '中国移动（移动出口）'),
			E('option', { value: 'CHINAUNICOM', selected: cfg.service === 'CHINAUNICOM' ? '' : null }, '中国联通（联通出口）'),
			E('option', { value: 'EDUNET', selected: cfg.service === 'EDUNET' ? '' : null }, '校园网（教育网 internet）')
		]);
		var inpMainUrl = E('input', { type: 'text', 'class': 'cbi-input-text', value: cfg.main_url || 'http://192.168.2.135/' });
		var inpPortalUrl = E('input', { type: 'text', 'class': 'cbi-input-text', value: cfg.portal_url || 'https://netportal.scu.edu.cn/' });
		var inpPingHosts = E('input', { type: 'text', 'class': 'cbi-input-text', value: cfg.ping_hosts || '223.5.5.5 119.29.29.29' });
		var inpCheckInt = E('input', { type: 'number', 'class': 'cbi-input-text', min: '2', max: '300', value: cfg.check_interval || '5' });
		var inpPingAtt = E('input', { type: 'number', 'class': 'cbi-input-text', min: '1', max: '20', value: cfg.ping_attempts || '3' });
		var inpPingTo = E('input', { type: 'number', 'class': 'cbi-input-text', min: '1', max: '10', value: cfg.ping_timeout || '2' });
		var inpHealthy = E('input', { type: 'number', 'class': 'cbi-input-text', min: '0', max: '86400', value: cfg.healthy_log_interval || '300' });
		var inpMaxAtt = E('input', { type: 'number', 'class': 'cbi-input-text', min: '0', max: '100', value: cfg.max_attempts_allowed || '0' });

		function field(title, inputEl, desc) {
			return E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, title),
				E('div', { 'class': 'cbi-value-field' }, [
					inputEl,
					desc ? E('div', { 'class': 'cbi-value-description', id: title === '密码' ? 'scu_pw_hint' : null }, desc) : ''
				])
			]);
		}

		var saveBtn = E('button', {
			'class': 'cbi-button cbi-button-save',
			click: function() {
				saveBtn.disabled = true;
				callSaveConfig(
					inpMainUrl.value,
					inpPortalUrl.value,
					inpUser.value,
					inpPass.value,
					selExit.value,
					inpPingHosts.value,
					inpPingAtt.value,
					inpPingTo.value,
					inpCheckInt.value,
					inpHealthy.value,
					inpMaxAtt.value
				).then(function(res) {
					if (res && res.ok) {
						inpPass.value = '';
						ui.addNotification(null, E('p', {}, res.message || '配置已保存'), 'info');
						return callGetStatus().then(function(st) { self.updateStatusUI(st); });
					}
					ui.addNotification(null, E('p', {}, (res && res.message) || '保存失败'), 'error');
				}).catch(function(err) {
					ui.addNotification(null, E('p', {}, '保存失败：' + (err.message || err)), 'error');
				}).finally(function() {
					saveBtn.disabled = false;
				});
			}
		}, '保存并应用');

		var logBox = E('pre', {
			id: 'scu_log_box',
			style: 'background:#14181f;color:#d6e0f0;padding:12px;border-radius:6px;max-height:320px;overflow:auto;font-size:12px;line-height:1.45;white-space:pre-wrap;word-break:break-all;'
		}, '(加载中...)');

		var root = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, 'SCUNET 自动登录'),
			E('div', { 'class': 'cbi-map-descr' }, '四川大学校园网锐捷 ePortal 自动保活（动态抓取重定向参数 + OpenSSL RSA 零填充加密 + 双重 URL 编码）。配置文件权限为 0600，界面不回传明文密码。'),

			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '运行状态与控制'),
				statusTable,
				actionsBar
			]),

			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '参数配置'),
				field('学号 / 账号', inpUser, '用于 ePortal 认证的学工号'),
				field('密码', inpPass, '已保存密码（留空表示保持原密码不变）'),
				field('出口运营商', selExit, '宿舍走电信宽带选「中国电信」，教学区选「校园网」'),
				field('探测入口 MAIN_URL', inpMainUrl, '默认 http://192.168.2.135/'),
				field('门户地址 PORTAL_URL', inpPortalUrl, '默认 https://netportal.scu.edu.cn/'),
				field('连通性探测 IP', inpPingHosts, '多个 IP 用空格分隔，全部不可达才触发登录'),
				field('检测间隔（秒）', inpCheckInt, '在线时每轮检测间隔，建议 5~30'),
				field('单轮重试次数 / 超时', E('div', {}, [ inpPingAtt, E('span', {}, ' 次 / 超时 '), inpPingTo, E('span', {}, ' 秒') ]), '避免瞬时抖动误触发登录'),
				field('健康日志间隔（秒）', inpHealthy, '设为 0 表示每轮均记录'),
				field('最大连续重试次数', inpMaxAtt, '0 表示无限重试（带退避）'),
				E('div', { 'class': 'cbi-page-actions' }, [ saveBtn ])
			]),

			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, '运行日志（最近 80 行，每 5 秒刷新）'),
				logBox
			])
		]);

		setTimeout(function() { self.updateStatusUI(initial); }, 0);
		poll.add(function() {
			return L.resolveDefault(callGetStatus(), null).then(function(st) {
				self.updateStatusUI(st);
			});
		}, 5);

		return root;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});

