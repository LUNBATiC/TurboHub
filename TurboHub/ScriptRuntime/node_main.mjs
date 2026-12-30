// TurboHub local CatPawOpen bundle host.
// Runs inside the embedded Node runtime (and under desktop Node for protocol tests).
// Usage: node node_main.mjs <control.json>
// The app talks to this process over loopback HTTP with a random token; the token and port are written to control.json.
import http from 'node:http';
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

process.env.NODE_ENV = 'development';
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

// CatPawOpen bundles build a Fastify server on the server returned by this factory. We force loopback and an
// ephemeral port regardless of the port the bundle asks for.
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
    return rawListens.get(server)(0, '127.0.0.1', callback);
  };
  factoryServers.push(server);
  return server;
};

let active = null;

function stopActive() {
  if (!active) return;
  const previous = active;
  active = null;
  try { if (typeof previous.module?.stop === 'function') previous.module.stop(); } catch (error) { log('STOP ' + error.message); }
  for (const server of previous.servers || []) {
    try { server.closeAllConnections?.(); server.close(); } catch { }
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
  stopActive();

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
  const instance = await loadBundle(input);
  if (input.kind === 'config') {
    const result = await bundleFetch(instance, '/config', { method: 'GET' }, Number(input.timeoutMs) || 30000, true);
    return { ...result, port: instance.port, warning: instance.warning || undefined };
  }
  const api = String(input.api || '');
  const route = String(input.route || '');
  if (!/^\/[^?#\s]+$/.test(api) || !['init', 'home', 'category', 'search', 'detail', 'play'].includes(route)) {
    return { ok: false, errorKind: 'invalid', error: '无效的站点接口请求' };
  }
  const body = input.body === undefined || input.body === null ? {} : input.body;
  const timeoutMs = Math.min(120_000, Math.max(3_000, Number(input.timeoutMs) || 55_000));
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
      reply(res, 200, { ok: true, port: controlServer.address()?.port, bundlePort: active?.port || 0, loaded: active ? path.basename(active.script) : '' });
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
  const body = JSON.stringify({ port, token, version: 1, bundlePort: active?.port || 0 });
  try {
    fs.writeFileSync(controlTmp, body);
    fs.renameSync(controlTmp, controlFile);
    log(`CONTROL listening on 127.0.0.1:${port}`);
  } catch (error) {
    log('ANNOUNCE ' + (error?.message || String(error)));
  }
}

controlServer.on('error', error => log('CONTROL_ERROR ' + (error?.stack || String(error))));
controlServer.listen(0, '127.0.0.1', announce);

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
