import {mountAnnotation} from './owner-annotation.mjs';
import {mountWeeklyTabs} from './owner-weekly.mjs';
'use strict';
// Initial single-page auth: no persistent tokens, no third-party script, no signup.
// All server data requests must use authenticated access token and RLS, never UI visibility.
(() => {
  const $ = id => document.getElementById(id);
  const form = $('login'), workspace = $('workspace'), status = $('status');
  const password = $('password'), submit = $('submit'), logout = $('logout');
  const bureauTitles = Object.freeze({prediction:'04 / 研判处', annotation:'05 / 评注处', review:'06 / 复盘处'});
  const selected = new URLSearchParams(window.location.search).get('bureau');
  const descriptions = Object.freeze({prediction:'技术预测与职业研判', annotation:'每日反馈、每周分析与调整策略', review:'月度及年度情报复盘'});
  if (Object.hasOwn(bureauTitles, selected)) {
    $('gate-title').textContent = bureauTitles[selected];
    $('workspace-title').textContent = bureauTitles[selected] + ' · 已授权';
    $('workspace-description').textContent = descriptions[selected] + '。';
  }
  let config = null, accessToken = null, expiresAt = 0, timer = null, busy = false;
  let sessionEpoch = 0, sessionAbort = null, cleanupAnnotation = null;
  const setStatus = text => { status.textContent = text; };
  function lock(message) {
    sessionEpoch++; sessionAbort?.abort(); sessionAbort = null;
    cleanupAnnotation?.(); cleanupAnnotation = null;
    accessToken = null; expiresAt = 0; clearTimeout(timer); timer = null;
    workspace.hidden = true; $('restriction').hidden = false; password.value = ''; form.hidden = !config;
    password.disabled = submit.disabled = !config || busy;
    setStatus(message);
  }
  async function request(path, {token = null, body = {}, method = 'POST', prefer = null, signal = null} = {}) {
    if (!config) throw Error('not configured');
    const headers = {'apikey': config.publishableKey, 'Content-Type': 'application/json'};
    if (token) headers.Authorization = 'Bearer ' + token;
    if (prefer) headers.Prefer = prefer;
    const response = await fetch(config.supabaseUrl + path, {
      method, headers, body: method === 'GET' || method === 'DELETE' ? undefined : JSON.stringify(body),
      credentials: 'omit', cache: 'no-store', redirect: 'error', referrerPolicy: 'no-referrer',
      signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(25000)]) : AbortSignal.timeout(25000)
    });
    if (!response.ok) { const e = Error('request rejected'); e.status = response.status; throw e; }
    if (response.status === 204 || response.headers.get('content-length') === '0') return null;
    const text = await response.text(); return text ? JSON.parse(text) : null;
  }
  async function annotationRequest(options) {
    expireIfNeeded();
    if (!accessToken || !sessionAbort || selected !== 'annotation') throw Error('locked');
    const epoch = sessionEpoch, token = accessToken;
    const match = /^\/rest\/v1\/si6_(issue_assessments|annotations|bookmarks|weekly_outputs|weekly_targets|weekly_feedback)\?/.exec(options.path);
    const ownerRpc = ['/rest/v1/rpc/si6_adaptation_status','/rest/v1/rpc/si6_set_adaptation_paused','/rest/v1/rpc/si6_owner_strategy_policy'].includes(options.path) && options.method==='POST';
    if (!ownerRpc && (!match || !['GET','POST','DELETE'].includes(options.method) || (['weekly_outputs','weekly_targets'].includes(match[1]) && options.method !== 'GET'))) throw Error('scope');
    try {
      const value = await request(options.path, {...options,token,signal:sessionAbort.signal});
      expireIfNeeded();
      if (!accessToken || epoch !== sessionEpoch) throw Error('stale');
      return value;
    } catch (e) {
      if (epoch === sessionEpoch && (e.status === 401 || e.status === 403)) lock('私人数据访问授权已失效，请重新登录。');
      throw Error('private request failed');
    }
  }
  async function revoke(token) {
    if (token) await request('/auth/v1/logout?scope=local', {token});
  }
  async function verifyOwner(token) {
    return (await request('/rest/v1/rpc/si6_is_owner', {token})) === true;
  }
  function expireIfNeeded() {
    if (accessToken && Date.now() >= expiresAt) lock('会话已过期，请重新登录。');
  }
  form.addEventListener('submit', async event => {
    event.preventDefault();
    if (!config || busy || accessToken) return;
    busy = true; password.disabled = submit.disabled = true;
    const credentials = {password: password.value};
    password.value = '';
    setStatus('正在验证身份。');
    let issued = null;
    const attempt = sessionEpoch;
    try {
      const session = await request('/functions/v1/si6-login', {body: credentials});
      credentials.password = '';
      issued = typeof session?.access_token === 'string' ? session.access_token : null;
      const expiry = Number(session?.expires_at || (Date.now()/1000 + Number(session?.expires_in))) * 1000;
      if (!issued || !Number.isFinite(expiry) || expiry <= Date.now() || !(await verifyOwner(issued))) {
        throw Error('not authorized');
      }
      if (attempt !== sessionEpoch) throw Error('stale login');
      // Limit the local session to one hour even if a server grants a longer lifetime.
      accessToken = issued; expiresAt = Math.min(expiry, Date.now() + 3600000);
      sessionAbort = new AbortController();
      timer = setTimeout(expireIfNeeded, Math.max(0, expiresAt - Date.now()));
      form.hidden = true; workspace.hidden = false; $('restriction').hidden = true;
      setStatus('已通过所有者身份及数据库授权检查。');
      if (selected === 'annotation') {
        $('workspace-placeholder').hidden = true;
        cleanupAnnotation = mountWeeklyTabs($('annotation-root'), annotationRequest, mountAnnotation);
      }
    } catch {
      if (issued) { try { await revoke(issued); } catch {} }
      lock('无法验证访问密码，请重试或检查认证服务。');
    } finally {
      credentials.password = ''; busy = false;
      if (!accessToken) password.disabled = submit.disabled = !config;
    }
  });
  logout.addEventListener('click', async () => {
    if (busy) return;
    busy = true; const token = accessToken;
    lock('已锁定本地工作区，正在结束服务器会话。');
    try {
      await revoke(token); setStatus('已退出登录。');
    } catch {
      setStatus('本地已退出，但服务器会话结束未确认；访问令牌到期前仍可能有效。');
    } finally {
      busy = false; password.disabled = submit.disabled = !config;
    }
  });
  // The browser never treats a stored token or an email match as owner authorization.
  // Re-check expiry on returning to a throttled/background tab.
  document.addEventListener('visibilitychange', expireIfNeeded);
  window.addEventListener('pagehide', () => lock('页面已关闭，请重新登录。'));
  window.addEventListener('pageshow', e => { if (e.persisted) lock('页面已恢复，请重新登录。'); });
  (async () => {
    try {
      const response = await fetch('./config.json', {cache:'no-store', credentials:'omit', redirect:'error'});
      if (!response.ok) throw Error('config');
      const c = await response.json();
      // Only the hosted project origin and modern publishable key are accepted.
      // Reject arbitrary URLs, paths, legacy JWTs and all privileged keys.
      if (c.enabled !== true ||
          typeof c.supabaseUrl !== 'string' || !/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(c.supabaseUrl) ||
          typeof c.publishableKey !== 'string' || !/^sb_publishable_[A-Za-z0-9_-]+$/.test(c.publishableKey)) {
        throw Error('disabled');
      }
      config = {supabaseUrl:c.supabaseUrl, publishableKey:c.publishableKey};
      lock('内容仅开发者可见。请输入访问密码。');
    } catch {
      config = null; lock('内部工作区尚未启用：认证服务配置及安全验收未完成。');
    }
  })();
})();
