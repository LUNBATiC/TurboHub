// TurboHub local CatPawOpen bundle host.
// Runs inside the embedded Node runtime (and under desktop Node for protocol tests).
// Usage: node node_main.mjs <control.json>
// The app talks to this process over loopback HTTP with a random token; the token and port are written to control.json.
import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { createRequire, syncBuiltinESMExports } from 'node:module';
import childProcess from 'node:child_process';

const controlFile = process.argv[2];
if (!controlFile) {
  process.stderr.write('missing control file argument\n');
  process.exit(2);
}
const root = path.dirname(controlFile);
const controlTmp = controlFile + '.tmp';
const relistenFile = controlFile + '.relisten';
const logFile = path.join(root, 'node-host.log');
fs.mkdirSync(root, { recursive: true });
// Keep relative writes inside a writable Application Support directory instead of the app bundle or "/".
try { process.chdir(root); } catch { }
try {
  fs.writeFileSync(path.join(root, 'package.json'), '{}\n');
  if (!fs.existsSync(relistenFile)) fs.writeFileSync(relistenFile, '');
} catch { }

const token = crypto.randomBytes(16).toString('hex');

function log(line) {
  try {
    const text = `[${new Date().toISOString()}] ${line}\n`;
    try {
      const stat = fs.statSync(logFile);
      if (stat.size > 256 * 1024) fs.writeFileSync(logFile, '');
    } catch { }
    fs.appendFileSync(logFile, text);
  } catch { }
}
function textOf(value) {
  if (typeof value === 'string') return value;
  try { return JSON.stringify(value); } catch { return String(value); }
}
function safeLog(...values) {
  try { log(values.map(textOf).join(' ')); } catch { }
}
Object.assign(console, { log: safeLog, info: safeLog, warn: safeLog, error: safeLog, debug: safeLog });
process.on('uncaughtException', error => log('UNCAUGHT ' + (error?.stack || textOf(error))));
process.on('unhandledRejection', error => log('UNHANDLED ' + (error?.stack || textOf(error))));

// Some bundles probe child_process. On iOS spawning is not available; fail fast with ENOSYS instead of aborting.
if (process.platform === 'ios') {
  try {
    const denied = name => file => {
      throw Object.assign(new Error(`${name} ${file} ENOSYS`), { errno: -78, code: 'ENOSYS', syscall: name, path: file });
    };
    for (const name of ['spawnSync', 'execSync', 'execFileSync']) childProcess[name] = denied(name);
    if (childProcess.ChildProcess?.prototype) {
      childProcess.ChildProcess.prototype.spawn = function ({ file }) {
        throw Object.assign(new Error(`spawn ${file} ENOSYS`), { errno: -78, code: 'ENOSYS', syscall: 'spawn', path: file });
      };
    }
    if (typeof syncBuiltinESMExports === 'function') syncBuiltinESMExports();
  } catch (error) {
    log('CHILD_PROCESS_PATCH ' + error.message);
  }
}

process.env.NODE_ENV = 'production';
process.env.HOST = '127.0.0.1';
process.env.DEV_HTTP_PORT = '0';
process.env.CATVOD_DISABLE_AUTOSTART = '1';

// Bundle -> app messages are optional. Returning 0 makes bundles skip sending them without failing.
globalThis.catDartServerPort = () => 0;

// A tiny file-backed ENV store, scoped to the active bundle profile.
let activeProfile = root;
function envPath() { return path.join(activeProfile, 'env.json'); }
function readEnv() {
  try { return JSON.parse(fs.readFileSync(envPath(), 'utf8')) || {}; } catch { return {}; }
}
function writeEnv(values) {
  try { fs.mkdirSync(activeProfile, { recursive: true }); fs.writeFileSync(envPath(), JSON.stringify(values)); } catch (error) { log('ENV_WRITE ' + error.message); }
}
globalThis.ENV = Object.freeze({
  get(key, fallback = '') {
    const value = readEnv()[String(key)];
    return typeof value === 'string' && value !== '' ? value : fallback;
  },
  set(key, value) {
    const values = readEnv();
    values[String(key)] = value == null ? '' : String(value);
    writeEnv(values);
  },
  delete(key) {
    const values = readEnv();
    delete values[String(key)];
    writeEnv(values);
  }
});

let factoryServers = [];
let rawListens = new WeakMap();
let preferredListenPort = 0;

// CatPawOpen bundles build a Fastify server on the server returned by this factory. We force loopback and an
// ephemeral port regardless of the port the bundle asks for. A forced reload may ask to reuse the previous
// port so active session URLs (poster proxy, website) keep working.
globalThis.catServerFactory = handler => {
  const server = http.createServer(function (req, res) {
    const fail = error => {
      log('HANDLER ' + (error?.stack || textOf(error)));
      try {
        if (!res.headersSent) res.writeHead(500, { 'content-type': 'application/json; charset=utf-8' });
        if (!res.writableEnded) res.end(JSON.stringify({ error: String(error?.message || error || 'handler failed') }));
      } catch { }
    };
    try {
      const result = handler.call(server, req, res);
      if (result && typeof result.then === 'function') result.catch(fail);
    } catch (error) { fail(error); }
  });
  rawListens.set(server, server.listen.bind(server));
  server.listen = (...args) => {
    const callback = args.find(arg => typeof arg === 'function');
    const requested = preferredListenPort;
    preferredListenPort = 0;
    const rawListen = rawListens.get(server);
    if (requested > 0) {
      const onError = error => {
        if (error?.code === 'EADDRINUSE') {
          server.removeListener('error', onError);
          log(`LISTEN retry ${requested} busy, using ephemeral`);
          rawListen(0, '127.0.0.1', () => callback?.());
        }
      };
      server.once('error', onError);
      return rawListen(requested, '127.0.0.1', () => {
        server.removeListener('error', onError);
        callback?.();
      });
    }
    return rawListen(0, '127.0.0.1', callback);
  };
  factoryServers.push(server);
  return server;
};

const PLAY_LINK_CACHE_TTL_MS = 60 * 60 * 1000;
let active = null;

async function stopActive() {
  if (!active) return;
  const previous = active;
  active = null;
  try { if (typeof previous.module?.stop === 'function') previous.module.stop(); } catch (error) { log('STOP ' + error.message); }
  for (const server of previous.servers || []) {
    try { server.closeAllConnections?.(); } catch { }
  }
  for (const server of previous.servers || []) {
    await new Promise(resolve => {
      let settled = false;
      const done = () => { if (!settled) { settled = true; resolve(); } };
      try {
        if (!server.listening) { done(); return; }
        server.close(() => done());
      } catch { done(); }
      setTimeout(done, 800);
    });
  }
  try {
    delete requireCacheEntry(previous.script);
    if (previous.config) delete requireCacheEntry(previous.config);
  } catch { }
}

let activeRequire = createRequire(import.meta.url);
function requireCacheEntry(file) {
  try {
    const resolved = activeRequire.resolve(file);
    delete activeRequire.cache[resolved];
  } catch { }
}

function wait(ms) { return new Promise(resolve => setTimeout(resolve, ms)); }

async function loadBundle({ script, config, profile }) {
  if (!script || !fs.existsSync(script)) throw Object.assign(new Error('找不到本地脚本文件'), { code: 'missing_script' });
  const stat = fs.statSync(script);
  const key = `${script}|${stat.size}|${stat.mtimeMs}|${config || ''}|${profile || ''}`;
  if (active && active.key === key) return active;
  await stopActive();

  const profileDir = profile || path.join(root, 'profile');
  fs.mkdirSync(profileDir, { recursive: true });
  activeProfile = profileDir;
  process.env.NODE_PATH = profileDir;
  // Node's module loader reads NODE_PATH at startup; Module._initPaths refreshes it for this profile.
  try {
    const Module = createRequire(import.meta.url)('node:module');
    Module._initPaths?.();
  } catch { }

  const req = createRequire(script);
  activeRequire = req;
  delete req.cache[script];
  let configValue = {};
  let configWarning = '';
  if (config && fs.existsSync(config)) {
    try {
      delete req.cache[config];
      const loaded = req(config);
      configValue = loaded?.default ?? loaded ?? {};
    } catch (error) {
      configWarning = '可选配置 index.config.js 加载失败：' + (error?.message || String(error));
      log('CONFIG ' + (error?.stack || String(error)));
    }
  }

  factoryServers = [];
  let exported;
  try {
    delete req.cache[script];
    exported = req(script);
  } catch (error) {
    throw Object.assign(new Error('脚本加载失败：' + (error?.message || String(error))), { code: 'script_load', detail: error?.stack || String(error) });
  }
  const startFn = typeof exported?.start === 'function'
    ? exported.start
    : (typeof exported?.default?.start === 'function' ? exported.default.start : null);
  if (!startFn) {
    throw Object.assign(new Error('脚本没有导出 start(config)，不是 CatPawOpen 兼容的 index.js'), { code: 'no_start' });
  }

  const startedAt = Date.now();
  try {
    await startFn(configValue);
  } catch (error) {
    for (const server of factoryServers) { try { server.close(); } catch { } }
    throw Object.assign(new Error('脚本启动失败：' + (error?.message || String(error))), { code: 'script_start', detail: error?.stack || String(error) });
  }

  let primary = null;
  while (Date.now() - startedAt < 35_000) {
    primary = factoryServers.find(server => server.listening) || null;
    if (primary) break;
    await wait(50);
  }
  if (!primary) {
    for (const server of factoryServers) { try { server.close(); } catch { } }
    throw Object.assign(new Error('脚本在 35 秒内没有启动 HTTP 服务'), { code: 'server_timeout' });
  }
  const port = primary.address().port;
  active = { key, script, config, module: exported, servers: factoryServers.slice(), server: primary, port, startedAt: Date.now(), warning: configWarning };
  log(`LOADED ${script} on 127.0.0.1:${port}${configWarning ? ' (' + configWarning + ')' : ''}`);
  return active;
}

// Loopback request to the bundle's Fastify server. Uses node:http instead of fetch so the host has no
// dependency on undici/Web APIs beyond classic Node built-ins.
function bundleFetch(instance, routePath, init, timeoutMs) {
  return new Promise(resolve => {
    const started = Date.now();
    const maxMs = Math.max(1000, Number(timeoutMs) || 30000);
    let settled = false;
    let timer = null;
    const finish = value => {
      if (settled) return;
      settled = true;
      if (timer) clearTimeout(timer);
      resolve(value);
    };
    const failed = (error, timedOut) => {
      const elapsedMs = Date.now() - started;
      return {
        ok: false,
        errorKind: timedOut ? 'timeout' : 'network',
        error: timedOut
          ? `站点在本机运行时内 ${Math.round(maxMs / 1000)} 秒内没有完成请求`
          : `本机运行时请求失败：${error?.message || String(error)}`,
        detail: `${routePath} · ${elapsedMs} ms`,
        elapsedMs
      };
    };
    const body = init && init.body ? String(init.body) : '';
    const headers = { ...((init && init.headers) || {}) };
    if (body) headers['content-length'] = Buffer.byteLength(body);
    const request = http.request({
      host: '127.0.0.1',
      port: instance.port,
      path: routePath,
      method: (init && init.method) || 'GET',
      headers
    }, response => {
      const chunks = [];
      response.on('data', chunk => chunks.push(chunk));
      response.on('end', () => finish({
        ok: true,
        status: response.statusCode || 0,
        text: Buffer.concat(chunks).toString('utf8'),
        elapsedMs: Date.now() - started
      }));
      response.on('error', error => finish(failed(error, false)));
    });
    timer = setTimeout(() => {
      request.destroy();
      finish(failed(new Error('request timeout'), true));
    }, maxMs);
    request.on('error', error => finish(failed(error, false)));
    if (body) request.write(body);
    request.end();
  });
}

async function handleCall(input) {
  const isPlay = input.kind === 'site' && String(input.route || '') === 'play';
  const cacheExpired = isPlay && active && (Date.now() - Number(active.startedAt || 0)) > PLAY_LINK_CACHE_TTL_MS;
  const forceReload = input.kind === 'reload' || input.forceReload === true || cacheExpired;
  if (forceReload) {
    const previousPort = active?.port || 0;
    if (cacheExpired) log(`CACHE play links expired after ${Math.round((Date.now() - active.startedAt) / 60000)} min, reloading ${path.basename(active.script)}`);
    await stopActive();
    if (previousPort > 0) preferredListenPort = previousPort;
  }
  const instance = await loadBundle(input);
  if (input.kind === 'reload') {
    log(`RELOAD ${path.basename(instance.script)} on 127.0.0.1:${instance.port}`);
    return { ok: true, port: instance.port, warning: instance.warning || undefined, elapsedMs: 0 };
  }
  if (input.kind === 'config') {
    const result = await bundleFetch(instance, '/config', { method: 'GET' }, Number(input.timeoutMs) || 30000, true);
    return { ...result, port: instance.port, warning: instance.warning || undefined };
  }
  if (input.kind === 'web') {
    const route = String(input.route || '');
    if (!/^\/website\/api\/[A-Za-z0-9_./-]*(?:\?[A-Za-z0-9_.=&%:-]*)?$/.test(route)) {
      return { ok: false, errorKind: 'invalid', error: '无效的配置中心接口请求' };
    }
    const method = String(input.method || 'GET').toUpperCase();
    if (!['GET', 'POST', 'PUT', 'DELETE'].includes(method)) {
      return { ok: false, errorKind: 'invalid', error: '不支持的配置中心请求方法' };
    }
    const timeoutMs = Math.min(60_000, Math.max(3_000, Number(input.timeoutMs) || 25_000));
    const init = { method, headers: {} };
    if (input.body !== undefined && input.body !== null && method !== 'GET' && method !== 'DELETE') {
      init.headers['content-type'] = 'application/json';
      init.body = JSON.stringify(input.body);
    }
    const result = await bundleFetch(instance, route, init, timeoutMs, false);
    return { ...result, port: instance.port, warning: instance.warning || undefined };
  }
  const api = String(input.api || '');
  const route = String(input.route || '');
  if (!/^\/[^?#\s]+$/.test(api) || !['init', 'home', 'category', 'search', 'detail', 'play'].includes(route)) {
    return { ok: false, errorKind: 'invalid', error: '无效的站点接口请求' };
  }
  const body = input.body === undefined || input.body === null ? {} : input.body;
  const timeoutMs = Math.min(120_000, Math.max(3_000, Number(input.timeoutMs) || 55_000));
  if (cacheExpired) {
    // The bundle was just restarted to drop expired play-link cache; re-run the site's init once.
    const initRoute = `${api}/init`;
    try {
      await bundleFetch(instance, initRoute, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: '{}'
      }, 18_000, false);
    } catch { }
  }
  const result = await bundleFetch(instance, `${api}/${route}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body)
  }, timeoutMs, false);
  return { ...result, port: instance.port, warning: instance.warning || undefined };
}

function readJSON(req, limit = 2 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', chunk => {
      size += chunk.length;
      if (size > limit) { reject(new Error('request body too large')); req.destroy(); return; }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try {
        const text = Buffer.concat(chunks).toString('utf8');
        resolve(text ? JSON.parse(text) : {});
      } catch (error) { reject(error); }
    });
    req.on('error', reject);
  });
}

function reply(res, status, body) {
  if (res.writableEnded || res.destroyed) return;
  const payload = Buffer.from(JSON.stringify(body), 'utf8');
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'content-length': payload.length });
  res.end(payload);
}

// MARK: - Local media proxy
// External players only receive one loopback URL. This proxy sits in front of:
// - the CatPaw bundle's own loopback proxy (headers/pst are handled by the bundle), and
// - direct cloud/CDN URLs that require headers (for example 115 original quality),
// adds Range/HEAD support, follows redirects, and rewrites HLS playlists so every child request also goes through
// TurboHub. The app keeps this process alive with background audio while an external player is in the foreground.

const mediaSessions = new Map();
const MEDIA_SESSION_TTL = 24 * 60 * 60 * 1000;
const MAX_MEDIA_SESSIONS = 512;
let mediaPort = 0;

function normalizeHeaderMap(input) {
  const out = {};
  if (!input || typeof input !== 'object' || Array.isArray(input)) return out;
  for (const [rawKey, rawValue] of Object.entries(input)) {
    const key = String(rawKey || '').trim().toLowerCase();
    if (!key || !/^[!#$%&'*+\-.^_`|~0-9a-z]+$/.test(key)) continue;
    if (['host', 'connection', 'content-length', 'transfer-encoding', 'keep-alive', 'upgrade'].includes(key)) continue;
    if (rawValue === undefined || rawValue === null) continue;
    const value = String(rawValue).replace(/[\r\n]+/g, ' ').trim();
    if (!value) continue;
    out[key] = value;
  }
  return out;
}

function isLoopbackHost(hostname) {
  const host = String(hostname || '').replace(/^\[|\]$/g, '').toLowerCase();
  return host === '127.0.0.1' || host === 'localhost' || host === '::1' || host === '0.0.0.0' || host.startsWith('127.');
}

function decodeProxyPstState(rawUrl) {
  try {
    const parsed = new URL(String(rawUrl || ''));
    let pst = parsed.searchParams.get('pst');
    if (!pst && parsed.search) {
      const match = /(?:^|&)pst=([^&]+)/i.exec(parsed.search.slice(1));
      if (match) pst = match[1];
    }
    if (!pst) return null;
    const text = String(pst).trim();
    const variants = new Set();
    const addVariants = value => {
      if (!value) return;
      const trimmed = String(value).trim();
      if (!trimmed) return;
      variants.add(trimmed);
      if (trimmed.includes(' ')) variants.add(trimmed.replace(/ /g, '+'));
    };
    addVariants(text);
    let decodedText = text;
    for (let round = 0; round < 2; round++) {
      try {
        const next = decodeURIComponent(decodedText);
        if (next === decodedText) break;
        decodedText = next;
        addVariants(decodedText);
      } catch { break; }
    }
    for (const candidate of variants) {
      const cleaned = candidate.replace(/\s+/g, '').replace(/=+$/, '');
      if (!cleaned) continue;
      for (const encoding of ['base64url', 'base64']) {
        try {
          const state = JSON.parse(Buffer.from(cleaned, encoding).toString('utf8'));
          if (state && typeof state === 'object') {
            const rawUpstream = state.url ?? state.u ?? state.link;
            if (rawUpstream) {
              let headerSource = state.headers ?? state.header ?? {};
              if (typeof headerSource === 'string') {
                try { headerSource = JSON.parse(headerSource); } catch { headerSource = {}; }
              }
              return {
                url: normalizeUpstreamURL(rawUpstream),
                headers: normalizeHeaderMap(headerSource)
              };
            }
          }
        } catch { }
      }
    }
    return null;
  } catch { return null; }
}

function normalizeUpstreamURL(raw) {
  let text = String(raw || '').trim();
  if (!text) return '';
  text = text.replace(/&amp;/gi, '&');
  // 百度 dlink：| 必须转义为 %7C，否则百度验签失败（未转义的 | 会触发
  // 整条重编码，把签名里的 %2F/%3D 变成 %252F/%253D），上游 403 → 代理 502。
  text = text.replace(/\|/g, '%7C');
  if (text.startsWith('//')) text = 'https:' + text;
  try {
    const parsed = new URL(text);
    if (parsed.protocol === 'http:' || parsed.protocol === 'https:') return parsed.toString();
  } catch { }
  return '';
}

function isBaiduHost(hostname) {
  const host = String(hostname || '').toLowerCase();
  return /(^|\.)(baidu\.com|baidupcs\.com|bdstatic\.com|baidustatic\.com|bcebos\.com)$/.test(host);
}

const BAIDU_NETDISK_UA = 'netdisk;P2SP;2.2.60.26';
const BAIDU_BROWSER_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';

function loadBaiduProfileCredentials() {
  const profileDir = activeProfile || root;
  let cookie = '';
  let userAgent = '';
  const visit = (node, pathParts, depth) => {
    if (!node || typeof node !== 'object' || depth > 6) return;
    if (Array.isArray(node)) {
      for (const item of node) visit(item, pathParts, depth + 1);
      return;
    }
    for (const [rawKey, rawValue] of Object.entries(node)) {
      const key = String(rawKey || '').toLowerCase();
      const nextPath = pathParts.concat(key);
      const inBaidu = nextPath.some(part => part.includes('baidu'));
      if (typeof rawValue === 'string') {
        const value = rawValue.trim();
        if (!value) continue;
        if (inBaidu && !cookie && (key.includes('cookie') || (key.includes('baidu') && value.includes('=') && value.length > 16))) {
          if (value.includes('=')) cookie = value;
        }
        if (inBaidu && !userAgent && (key === 'ua' || key.endsWith('.ua') || key.includes('user-agent') || key.includes('useragent'))) {
          userAgent = value;
        }
      } else if (rawValue && typeof rawValue === 'object') {
        visit(rawValue, nextPath, depth + 1);
      }
    }
  };
  for (const name of ['wexfnwconfig.json', 'env.json']) {
    if (cookie && userAgent) break;
    let parsed = null;
    try { parsed = JSON.parse(fs.readFileSync(path.join(profileDir, name), 'utf8')); } catch { continue; }
    if (!parsed || typeof parsed !== 'object') continue;
    if (parsed.pan && typeof parsed.pan === 'object') visit(parsed.pan, ['pan'], 0);
    if (!cookie) visit(parsed, [], 0);
  }
  return { cookie, userAgent };
}

function enhanceBaiduHeaders(base, session, overrideUA) {
  const out = { ...(base || {}) };
  const existingUA = String(out['user-agent'] || '').trim();
  if (overrideUA) {
    if (existingUA !== overrideUA) out['user-agent'] = overrideUA;
  } else if (!existingUA) {
    out['user-agent'] = String(session?.baiduUserAgent || '').trim() || BAIDU_NETDISK_UA;
  }
  if (!String(out.referer || '').trim()) out.referer = 'https://pan.baidu.com/';
  if (!String(out.cookie || '').trim() && session?.baiduCookie) out.cookie = session.baiduCookie;
  return out;
}

function sanitizeMediaName(name, fallback = 'video') {
  let text = String(name || '').replace(/[\\/:*?"<>|\r\n\t#%]/g, ' ').replace(/\s+/g, ' ').trim();
  if (!text) text = fallback;
  if (text.length > 120) text = text.slice(0, 120).trim();
  return text || fallback;
}

function cleanupMediaSessions() {
  const now = Date.now();
  for (const [id, session] of mediaSessions) {
    if (now - Number(session.lastAccess || session.createdAt || 0) > MEDIA_SESSION_TTL && !session.active) {
      mediaSessions.delete(id);
    }
  }
  while (mediaSessions.size > MAX_MEDIA_SESSIONS) {
    let oldestId = null;
    let oldest = Infinity;
    for (const [id, session] of mediaSessions) {
      const time = Number(session.lastAccess || session.createdAt || 0);
      if (time < oldest) { oldest = time; oldestId = id; }
    }
    if (!oldestId) break;
    mediaSessions.delete(oldestId);
  }
}

function createMediaSession({ url, headers, fallbackHeaders, filename, backupURL = '', baidu = false, baiduCookie = '', baiduUserAgent = '' }) {
  cleanupMediaSessions();
  const id = crypto.randomBytes(16).toString('hex');
  const session = {
    id,
    url,
    headers: normalizeHeaderMap(headers),
    fallbackHeaders: normalizeHeaderMap(fallbackHeaders),
    backupURL: String(backupURL || ''),
    baidu: Boolean(baidu),
    baiduCookie: String(baiduCookie || ''),
    baiduUserAgent: String(baiduUserAgent || ''),
    filename: sanitizeMediaName(filename),
    createdAt: Date.now(),
    lastAccess: Date.now(),
    active: 0
  };
  mediaSessions.set(id, session);
  return session;
}

function mediaSessionURL(session) {
  return `http://127.0.0.1:${mediaPort}/m/${session.id}/${encodeURIComponent(session.filename)}`;
}

function proxiedChildURL(parent, rawReference, fallbackName) {
  let absolute;
  try {
    absolute = new URL(String(rawReference || '').trim(), parent.currentURL || parent.url).toString();
  } catch { return rawReference; }
  if (!/^https?:\/\//i.test(absolute)) return rawReference;
  let name = fallbackName || 'segment.ts';
  try {
    const childURL = new URL(absolute);
    const last = childURL.pathname.split('/').filter(Boolean).pop();
    if (last) name = sanitizeMediaName(decodeURIComponent(last), name);
  } catch { }
  if (!/\.[a-z0-9]{1,5}$/i.test(name)) name += fallbackName === 'key.key' ? '.key' : '.ts';
  const child = createMediaSession({
    url: absolute,
    headers: parent.headers,
    fallbackHeaders: parent.fallbackHeaders,
    filename: name,
    baidu: parent.baidu,
    baiduCookie: parent.baiduCookie,
    baiduUserAgent: parent.baiduUserAgent
  });
  return mediaSessionURL(child);
}

function rewriteHlsPlaylist(text, baseURL, parent) {
  parent.currentURL = baseURL;
  return String(text).split(/\r?\n/).map(line => {
    const trimmed = line.trim();
    if (!trimmed) return line;
    if (trimmed.startsWith('#')) {
      const fallback = /^#EXT-X-KEY/i.test(trimmed) ? 'key.key' : 'resource.ts';
      return line.replace(/URI="([^"]+)"/gi, (_match, reference) => `URI="${proxiedChildURL(parent, reference, fallback)}"`);
    }
    if (/^[a-z][a-z0-9+.-]*:/i.test(trimmed) && !/^https?:/i.test(trimmed)) return line;
    return proxiedChildURL(parent, trimmed, 'segment.ts');
  }).join('\n');
}

function forwardMediaRequest(req, res, session) {
  const method = String(req.method || 'GET').toUpperCase();
  if (method !== 'GET' && method !== 'HEAD') {
    res.writeHead(405, { allow: 'GET, HEAD' });
    res.end();
    return;
  }
  session.active += 1;
  session.lastAccess = Date.now();
  let released = false;
  const release = () => {
    if (released) return;
    released = true;
    session.active = Math.max(0, session.active - 1);
    session.lastAccess = Date.now();
  };
  res.on('close', release);
  res.on('finish', release);

  const rangeHeader = req.headers.range;
  function sendFailure(status, message) {
    if (res.destroyed) return;
    if (res.headersSent) {
      try { res.destroy(); } catch { }
      return;
    }
    log(`MEDIA fail ${session.id.slice(0, 8)} ${status} ${message}`);
    res.writeHead(status, { 'content-type': 'text/plain; charset=utf-8' });
    res.end(message);
  }

  const candidates = [];
  const seenCandidates = new Set();
  const addCandidate = (url, headerBase, options = {}) => {
    if (!url) return;
    const headers = normalizeHeaderMap(headerBase || {});
    const headAsRange = Boolean(options.headAsRange);
    const ignoreRange = Boolean(options.ignoreRange);
    const signature = [url, headAsRange ? 'HEAD-GET' : method, ignoreRange ? 'no-range' : 'range', JSON.stringify(headers)].join('|');
    if (seenCandidates.has(signature)) return;
    seenCandidates.add(signature);
    candidates.push({ url, headers, headAsRange, ignoreRange });
  };

  let primaryHost = '';
  try { primaryHost = new URL(session.url).hostname; } catch { }
  const primaryIsLoopback = isLoopbackHost(primaryHost);
  const primaryHeaders = primaryIsLoopback
    ? { ...(session.headers || {}) }
    : { ...(session.fallbackHeaders || {}), ...(session.headers || {}) };
  addCandidate(session.url, primaryHeaders);
  if (session.baidu) {
    addCandidate(session.url, enhanceBaiduHeaders(primaryHeaders, session, null));
    addCandidate(session.url, enhanceBaiduHeaders(primaryHeaders, session, BAIDU_BROWSER_UA));
    if (!primaryIsLoopback) {
      const pstHeaders = { ...(session.fallbackHeaders || {}) };
      addCandidate(session.url, pstHeaders);
      addCandidate(session.url, enhanceBaiduHeaders(pstHeaders, session, null));
    }
  }
  if (session.backupURL && session.backupURL !== session.url) {
    const backupHeaders = { ...(session.headers || {}) };
    addCandidate(session.backupURL, backupHeaders);
    if (session.baidu) {
      addCandidate(session.backupURL, enhanceBaiduHeaders(backupHeaders, session, null));
      addCandidate(session.backupURL, enhanceBaiduHeaders(backupHeaders, session, BAIDU_BROWSER_UA));
    }
  }
  if (method === 'HEAD' && session.baidu) {
    for (const candidate of candidates.slice()) {
      addCandidate(candidate.url, candidate.headers, { headAsRange: true, ignoreRange: candidate.ignoreRange });
    }
  }

  let currentReq = null;
  let lastFailure = '';
  let responseFinished = false;
  res.on('finish', () => { responseFinished = true; });
  res.on('close', () => {
    responseFinished = true;
    if (!res.writableEnded) { try { currentReq?.destroy(); } catch { } }
  });
  req.on('aborted', () => { try { currentReq?.destroy(); } catch { } });

  function retryNext(index, reason) {
    if (index + 1 >= candidates.length) return false;
    const next = candidates[index + 1];
    let host = 'unknown';
    try { host = new URL(next.url).host; } catch { }
    log(`MEDIA retry ${session.id.slice(0, 8)} ${reason} -> candidate ${index + 2}/${candidates.length} ${host}`);
    attempt(index + 1, next.url, 0);
    return true;
  }

  function attempt(index, targetURL, hops) {
    const candidate = candidates[index];
    if (!candidate) {
      sendFailure(502, lastFailure || '媒体代理请求失败');
      return;
    }
    let parsed;
    try { parsed = new URL(targetURL); } catch {
      lastFailure = '无效的媒体地址';
      if (retryNext(index, 'invalid url')) return;
      sendFailure(502, '无效的媒体地址');
      return;
    }
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
      lastFailure = '不支持的媒体协议';
      if (retryNext(index, 'unsupported protocol')) return;
      sendFailure(502, '不支持的媒体协议');
      return;
    }
    const headers = { ...candidate.headers };
    if (hops > 0) {
      const redirected = { ...(session.fallbackHeaders || {}), ...headers };
      Object.assign(headers, session.baidu ? enhanceBaiduHeaders(redirected, session, null) : redirected);
    }
    const headProbe = method === 'HEAD' && candidate.headAsRange;
    const upstreamMethod = headProbe ? 'GET' : method;
    if (rangeHeader && !candidate.ignoreRange && !headers.range) {
      headers.range = Array.isArray(rangeHeader) ? rangeHeader[0] : String(rangeHeader);
    }
    if (headProbe && !headers.range) headers.range = 'bytes=0-0';
    if (!headers.accept) headers.accept = '*/*';
    if (!headers['accept-encoding']) headers['accept-encoding'] = 'identity';

    const lib = parsed.protocol === 'https:' ? https : http;
    let upstreamReq;
    try {
      upstreamReq = lib.request({
        protocol: parsed.protocol,
        hostname: parsed.hostname,
        port: parsed.port || (parsed.protocol === 'https:' ? 443 : 80),
        path: (parsed.pathname || '/') + (parsed.search || ''),
        method: upstreamMethod,
        headers
      }, upstreamRes => {
        const status = upstreamRes.statusCode || 502;
        if (status >= 400 && status !== 416 && index + 1 < candidates.length) {
          upstreamRes.resume();
          retryNext(index, `upstream ${status}`);
          return;
        }
        if ([301, 302, 303, 307, 308].includes(status) && upstreamRes.headers.location && hops < 5) {
          upstreamRes.resume();
          let nextURL = '';
          try { nextURL = new URL(String(upstreamRes.headers.location), targetURL).toString(); } catch { }
          if (nextURL) {
            attempt(index, nextURL, hops + 1);
            return;
          }
          lastFailure = '重定向地址无效';
          if (retryNext(index, 'bad redirect')) return;
          sendFailure(502, '重定向地址无效');
          return;
        }
        const lowered = {};
        for (const [key, value] of Object.entries(upstreamRes.headers || {})) lowered[key.toLowerCase()] = value;
        const contentType = String(lowered['content-type'] || '').toLowerCase();
        let pathIsHLS = false;
        try { pathIsHLS = /\.m3u8$/i.test(parsed.pathname); } catch { }
        const forwarded = {};
        for (const key of ['content-type', 'content-length', 'content-range', 'accept-ranges', 'etag', 'last-modified', 'cache-control', 'content-disposition', 'content-encoding', 'expires']) {
          if (lowered[key] !== undefined) forwarded[key] = lowered[key];
        }
        if (!forwarded['accept-ranges'] && status === 206) forwarded['accept-ranges'] = 'bytes';
        forwarded['access-control-allow-origin'] = '*';

        if (headProbe && status >= 200 && status < 300) {
          let outStatus = status;
          if (status === 206) {
            outStatus = 200;
            const match = /bytes\s+\d+-\d+\/(\d+)/i.exec(String(lowered['content-range'] || ''));
            if (match && match[1]) forwarded['content-length'] = match[1];
            delete forwarded['content-range'];
            forwarded['accept-ranges'] = 'bytes';
          }
          res.writeHead(outStatus, forwarded);
          res.end();
          responseFinished = true;
          try { upstreamRes.destroy(); } catch { }
          return;
        }

        if (status >= 200 && status < 300 && method === 'GET' && (pathIsHLS || contentType.includes('mpegurl'))) {
          const chunks = [];
          let size = 0;
          let oversized = false;
          upstreamRes.on('data', chunk => {
            if (oversized) return;
            size += chunk.length;
            if (size > 6 * 1024 * 1024) {
              oversized = true;
              chunks.length = 0;
              return;
            }
            chunks.push(chunk);
          });
          upstreamRes.on('end', () => {
            if (res.headersSent || res.writableEnded || res.destroyed) return;
            if (oversized) { sendFailure(502, 'HLS 播放列表过大'); return; }
            const original = Buffer.concat(chunks).toString('utf8');
            const rewritten = rewriteHlsPlaylist(original, parsed.toString(), session);
            const payload = Buffer.from(rewritten, 'utf8');
            res.writeHead(200, {
              'content-type': 'application/vnd.apple.mpegurl; charset=utf-8',
              'content-length': String(payload.length),
              'cache-control': 'no-cache',
              'access-control-allow-origin': '*'
            });
            res.end(payload);
            responseFinished = true;
          });
          upstreamRes.on('error', error => sendFailure(502, '读取 HLS 播放列表失败：' + (error?.message || error)));
          return;
        }
        res.writeHead(status, forwarded);
        if (method === 'HEAD' || status === 204 || status === 304) {
          res.end();
          responseFinished = true;
          upstreamRes.resume();
          return;
        }
        upstreamRes.on('error', error => { if (!res.writableEnded) res.destroy(error); });
        upstreamRes.pipe(res);
      });
    } catch (error) {
      lastFailure = '媒体代理请求失败：' + (error?.message || error);
      if (!res.headersSent && retryNext(index, 'request throw ' + (error?.code || error?.message))) return;
      sendFailure(502, lastFailure);
      return;
    }
    currentReq = upstreamReq;
    upstreamReq.setTimeout(30000, () => {
      try { upstreamReq.destroy(new Error('upstream timeout')); } catch { }
    });
    upstreamReq.on('error', error => {
      if (responseFinished) return;
      if (res.headersSent) { try { res.destroy(error); } catch { } return; }
      lastFailure = '媒体代理请求失败：' + (error?.message || error);
      if (retryNext(index, 'upstream error ' + (error?.code || error?.message))) return;
      sendFailure(502, lastFailure);
    });
    upstreamReq.end();
  }

  attempt(0, candidates[0]?.url || session.url, 0);
}

const mediaServer = http.createServer((req, res) => {
  try {
    const parsed = new URL(req.url || '/', 'http://127.0.0.1');
    const match = /^\/m\/([a-f0-9]+)(?:\/|$)/i.exec(parsed.pathname);
    if (!match) {
      res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' });
      res.end('not found');
      return;
    }
    const session = mediaSessions.get(match[1].toLowerCase());
    if (!session) {
      res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' });
      res.end('media session expired');
      return;
    }
    forwardMediaRequest(req, res, session);
  } catch (error) {
    log('MEDIA_HANDLER ' + (error?.stack || textOf(error)));
    try {
      if (!res.headersSent) res.writeHead(500, { 'content-type': 'text/plain; charset=utf-8' });
      if (!res.writableEnded) res.end('media proxy error');
    } catch { }
  }
});
mediaServer.on('error', error => {
  log('MEDIA_SERVER ' + (error?.stack || textOf(error)));
  if (!controlServer.listening) {
    try { controlServer.listen(0, '127.0.0.1', announce); } catch { }
  }
});

const controlServer = http.createServer(async (req, res) => {
  if (req.method !== 'POST' || req.headers['x-turbohub-token'] !== token) {
    reply(res, 403, { ok: false, error: 'forbidden' });
    return;
  }
  let input;
  try { input = await readJSON(req); } catch (error) { reply(res, 400, { ok: false, error: '无效的请求内容' }); return; }
  try {
    if (req.url === '/call') {
      const answer = await handleCall(input);
      reply(res, 200, answer);
      return;
    }
    if (req.url === '/ping') {
      reply(res, 200, { ok: true, port: controlServer.address()?.port, bundlePort: active?.port || 0, mediaPort, loaded: active ? path.basename(active.script) : '' });
      return;
    }
    if (req.url === '/media/register') {
      const target = String(input.url || '').trim();
      let parsed;
      try { parsed = new URL(target); } catch {
        reply(res, 200, { ok: false, error: '媒体地址无效' });
        return;
      }
      if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
        reply(res, 200, { ok: false, error: '只支持 HTTP 或 HTTPS 媒体地址' });
        return;
      }
      if (!mediaPort) {
        reply(res, 200, { ok: false, error: '本机媒体代理尚未就绪' });
        return;
      }
      const pstState = decodeProxyPstState(target);
      let sessionURL = target;
      let backupURL = '';
      let isBaidu = /baidu/i.test(parsed.pathname || '') || isBaiduHost(parsed.hostname);
      if (pstState && pstState.url) {
        const pstURL = normalizeUpstreamURL(pstState.url);
        if (pstURL) {
          let pstHost = '';
          try { pstHost = new URL(pstURL).hostname; } catch { }
          if (isBaiduHost(pstHost)) isBaidu = true;
          const pstIsLoopback = isLoopbackHost(pstHost);
          if (isBaidu && !pstIsLoopback) {
            sessionURL = pstURL;
            backupURL = target;
          }
        }
      }
      const profile = isBaidu ? loadBaiduProfileCredentials() : { cookie: '', userAgent: '' };
      const session = createMediaSession({
        url: sessionURL,
        headers: input.headers || {},
        fallbackHeaders: pstState ? pstState.headers : {},
        backupURL,
        filename: input.filename || 'video',
        baidu: isBaidu,
        baiduCookie: profile.cookie,
        baiduUserAgent: profile.userAgent
      });
      log(`MEDIA register ${session.id.slice(0, 8)} ${parsed.host} headers=${Object.keys(session.headers).length} pst=${pstState ? Object.keys(pstState.headers).length : 0}${backupURL ? ' direct=baidu' : ''}${isBaidu ? ` baidu=1 cookie=${session.baiduCookie ? 1 : 0} ua=${session.baiduUserAgent ? 1 : 0}` : ''}`);
      reply(res, 200, { ok: true, url: mediaSessionURL(session), id: session.id });
      return;
    }
    reply(res, 404, { ok: false, error: 'not found' });
  } catch (error) {
    log('CONTROL ' + (error?.stack || textOf(error)));
    reply(res, 200, {
      ok: false,
      errorKind: error?.code || 'runtime',
      error: error?.message || String(error),
      detail: error?.detail || error?.stack || undefined
    });
  }
});

function announce() {
  const port = controlServer.address()?.port || 0;
  const body = JSON.stringify({ port, token, version: 1, bundlePort: active?.port || 0, mediaPort });
  try {
    fs.writeFileSync(controlTmp, body);
    fs.renameSync(controlTmp, controlFile);
    log(`CONTROL listening on 127.0.0.1:${port}`);
  } catch (error) {
    log('ANNOUNCE ' + (error?.message || String(error)));
  }
}

controlServer.on('error', error => log('CONTROL_ERROR ' + (error?.stack || String(error))));
mediaServer.listen(0, '127.0.0.1', () => {
  try { mediaPort = mediaServer.address()?.port || 0; } catch { }
  log(`MEDIA listening on 127.0.0.1:${mediaPort}`);
  controlServer.listen(0, '127.0.0.1', announce);
});

// iOS may reclaim listening sockets while the app is suspended. The app touches relistenFile and we bind new ports.
let relistenChain = Promise.resolve();
function relistenBundle(instance) {
  if (!instance?.server) return Promise.resolve();
  return new Promise(resolve => {
    const server = instance.server;
    const done = () => { server.off('error', failed); server.off('listening', ready); resolve(); };
    const failed = error => { log('RELISTEN_BUNDLE ' + error.message); done(); };
    const ready = () => {
      try { instance.port = server.address()?.port || instance.port; } catch { }
      done();
    };
    server.once('error', failed);
    server.once('listening', ready);
    try {
      server.close();
      const listen = rawListens.get(server) || server.listen.bind(server);
      listen(0, '127.0.0.1');
    } catch (error) { failed(error); }
  });
}
function relistenAll() {
  relistenChain = relistenChain.then(async () => {
    log('RELISTEN requested');
    if (active) await relistenBundle(active);
    controlServer.close();
    controlServer.listen(0, '127.0.0.1', announce);
  }).catch(error => log('RELISTEN_ERROR ' + (error?.stack || String(error))));
  return relistenChain;
}
try {
  let timer = null;
  fs.watch(relistenFile, () => {
    clearTimeout(timer);
    timer = setTimeout(() => { relistenAll(); }, 60);
  });
} catch (error) {
  log('WATCH ' + (error?.message || String(error)));
}
