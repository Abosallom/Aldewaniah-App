'use strict';
/* Aldewaniah server — the whole backend in one program:
     website · database · live updates · photos · notifications · AI · backups
   Run:  node server/server.js        Settings: <data>/config.json (all optional)  */
const http = require('node:http');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { Store, fail, segments } = require('./store');
const makeRules = require('./rules');
const makeAuth = require('./auth');
const makeMedia = require('./media');
const makePush = require('./push');
const makeCopy = require('./copy');

const DEFAULTS = {
  port: 8787,
  host: '127.0.0.1',                      // only this machine; the tunnel brings members in
  project: 'aldewaniah-45158',
  site: 'https://app.aldewaniah.com',
  origins: ['https://app.aldewaniah.com'],
  webRoot: path.join(__dirname, '..'),
  aiUrl: 'http://127.0.0.1:11434',        // Ollama on this machine
  aiModel: 'gemma4:12b',
  aiTokens: 700,                          // longest answer; lower it on a machine without a graphics card
  aiSeconds: 90,                          // give up after this long
  aiKeep: '30m',                          // how long the model stays in memory; -1 = always
  pcAi: null,                             // { url, model }: a stronger model on the home PC, used whenever it answers
  oldMedia: 'https://aldewaniah-media.mulhaqdb.workers.dev',
  keepBackups: 14,
};
const STATUS = { 'permission-denied': 403, unauthenticated: 401, 'not-found': 404, aborted: 409, 'too-large': 413, unsupported: 415, 'resource-exhausted': 429, unavailable: 503 };
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml', '.ico': 'image/x-icon', '.woff2': 'font/woff2' };
const PUBLIC = /^\/(?:index\.html|privacy\.html|terms\.html|manifest\.json|sw\.js|firebase-messaging-sw\.js|(?:css|js|assets)\/[\w\-./]+)$/;
const AI_PROMPT = 'أنت «مساعد الديوانية»، مساعد ذكي ودود لتطبيق مجموعة «الديوانية». تساعد الأعضاء في استخدام التطبيق وأقسامه: الرئيسية، البطولات، الدردشة، الأعضاء، والأقسام التي تضم مكتبة الصور وحاسبة بلوت وحاسبة تركس والبازر والأوقات والقبلة وعجلة الحظ، ولوحة الإدارة للمشرفين. كما تجيب على الأسئلة العامة بشكل مفيد. أجب دائمًا بنفس لغة المستخدم (العربية أو الإنجليزية)، باختصار ووضوح وبأسلوب مهذب. إذا اقترح المستخدم تحسينًا للتطبيق، فشجّعه على إرساله للمشرف عبر زر «اقتراح للمشرف».';

function createApp(options = {}) {
  const dataDir = options.dataDir || process.env.ALDEWANIAH_DATA || path.join(os.homedir(), 'AldewaniahData');
  fs.mkdirSync(path.join(dataDir, 'backups'), { recursive: true });
  let saved = {};
  const cfgFile = path.join(dataDir, 'config.json');
  if (fs.existsSync(cfgFile)) saved = JSON.parse(fs.readFileSync(cfgFile, 'utf8'));   // a typo should stop startup, loudly
  const cfg = { ...DEFAULTS, ...saved, ...options };
  const log = cfg.log || ((...a) => console.log(new Date().toISOString(), ...a));
  const fetch = cfg.fetch || globalThis.fetch;

  const secretFile = path.join(dataDir, 'media-secret');
  if (!fs.existsSync(secretFile)) fs.writeFileSync(secretFile, crypto.randomBytes(32).toString('hex'), { mode: 0o600 });

  const store = new Store(path.join(dataDir, 'aldewaniah.db'));
  const rules = makeRules(store);
  const auth = makeAuth({ project: cfg.project, certs: cfg.certs, fetch });
  const media = makeMedia({ store, dir: path.join(dataDir, 'media'), secret: fs.readFileSync(secretFile, 'utf8') });
  const copy = makeCopy({ store, dataDir });
  const push = makePush({ store, keyFile: path.join(dataDir, 'service-account.json'), site: cfg.site, fetch, log });
  store.listeners.push(push.onEvents);

  // ---------- helpers ----------
  const denied = () => fail('permission-denied', 'Missing or insufficient permissions.');
  const send = (res, status, body) => { res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(JSON.stringify(body)); };
  const userOf = (req) => auth.verify(/^Bearer (.+)$/.exec(req.headers.authorization || '')?.[1]);
  const originOf = (req) => {
    const host = req.headers.host || 'localhost';
    return (/^(localhost|127\.|\[::1\])/.test(host) ? 'http://' : (req.headers['x-forwarded-proto'] || 'http') + '://') + host;
  };
  async function readJson(req) {
    const chunks = []; let n = 0;
    for await (const c of req) { if ((n += c.length) > 4e6) throw fail('too-large'); chunks.push(c); }
    try { return JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}'); } catch (e) { throw fail('invalid-argument', 'bad json'); }
  }
  async function memberOf(req) {
    const user = await userOf(req), w = rules.who(user);
    if (!w.approved) throw fail('unauthenticated', 'unauthorized');
    return { uid: user.uid, phone: user.phone, name: w.member.name || '', admin: w.admin };
  }
  const usage = new Map();
  function limit(uid, what, max, minutes) {
    const k = what + uid, now = Date.now(), recent = (usage.get(k) || []).filter((t) => now - t < minutes * 60000);
    if (recent.length >= max) throw fail('resource-exhausted', 'slow down');
    recent.push(now); usage.set(k, recent);
  }

  // ---------- reading ----------
  function read(user, q) {
    if (q.path) {
      segments(q.path, 0);
      const { data, v } = store.row(q.path);
      if (!rules.allow(user, 'get', q.path, data, null)) throw denied();
      return { data, v };
    }
    segments(q.col, 1);
    const ok = rules.allow(user, 'list', q.col, null, null);
    if (!ok) throw denied();
    let docs = store.query(q);
    if (ok === 'filter') docs = docs.filter((d) => rules.allow(user, 'get', q.col + '/' + d.id, d.data, null));
    return { docs };
  }

  // ---------- live updates: one stream per device, many watched queries ----------
  const conns = new Map();
  const emit = (c, msg) => c.res.write('data: ' + JSON.stringify(msg) + '\n\n');
  function refresh(c, id) {
    const sub = c.subs.get(id);
    if (!sub) return;
    try {
      const out = read(c.user, sub.q), key = JSON.stringify(out);
      if (key !== sub.last) { sub.last = key; emit(c, { id, ...out }); }
    } catch (e) { c.subs.delete(id); emit(c, { id, error: e.code || 'internal' }); }
  }
  store.listeners.push((events) => {
    const access = events.some((e) => e.col === 'members');           // someone was approved / removed
    for (const c of conns.values()) for (const [id, { q }] of c.subs)
      if (access || events.some((e) => (q.path ? e.path === q.path : e.col === q.col) || (q.path || q.col).startsWith(e.path + '/'))) refresh(c, id);
  });
  async function live(req, res) {
    const user = await userOf(req);
    if (req.headers.authorization && !user) throw fail('unauthenticated');
    const c = { id: crypto.randomUUID(), user, subs: new Map(), res };
    res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-store, no-transform', 'X-Accel-Buffering': 'no' });
    conns.set(c.id, c);
    const beat = setInterval(() => res.write(': \n\n'), 25000);
    // End with the login token; the app reconnects with a fresh one.
    const end = user && setTimeout(() => res.end(), Math.min(user.exp * 1000 - Date.now(), 2 ** 31 - 1));
    res.on('close', () => { clearInterval(beat); clearTimeout(end); conns.delete(c.id); });
    emit(c, { conn: c.id });
  }

  // ---------- AI: the home PC's strong model when it answers, otherwise the small one here ----------
  let pcRest = 0;
  async function ask(url, model, tokens, seconds, keep, messages) {
    try {
      const r = await fetch(url + '/api/chat', { method: 'POST', headers: { 'Content-Type': 'application/json' }, signal: AbortSignal.timeout(seconds * 1000),
        body: JSON.stringify({ model, stream: false, think: false, keep_alive: keep, options: { num_predict: tokens }, messages }) });
      if (r.ok) return (((await r.json()).message || {}).content || '').trim();
      log('ai:', model, r.status, (await r.text()).slice(0, 200));
    } catch (e) { log('ai:', model, e.message); }
    return '';
  }
  async function askPc(messages) {
    if (!cfg.pcAi || Date.now() < pcRest) return '';
    // A sleeping PC can leave the link half open, so knock first instead of making the member wait.
    const awake = await fetch(cfg.pcAi.url + '/api/version', { signal: AbortSignal.timeout(2000) }).then((r) => r.ok, () => false);
    const reply = awake ? await ask(cfg.pcAi.url, cfg.pcAi.model, 700, 40, '30m', messages) : '';
    if (!reply) pcRest = Date.now() + 60000;
    return reply;
  }
  async function chat(req, res) {
    const m = await memberOf(req);
    limit(m.uid, 'ai', 30, 10);
    const { messages } = await readJson(req);
    const history = (Array.isArray(messages) ? messages : [])
      .filter((x) => x && ['user', 'assistant'].includes(x.role) && typeof x.content === 'string')
      .slice(-12).map((x) => ({ role: x.role, content: x.content.slice(0, 2000) }));
    if (!history.length) throw fail('invalid-argument', 'no message');
    const asked = [{ role: 'system', content: AI_PROMPT }, ...history];
    // Together they must finish before the phones and Cloudflare give up, at 100 seconds.
    const reply = await askPc(asked) || await ask(cfg.aiUrl, cfg.aiModel, cfg.aiTokens, cfg.pcAi ? Math.min(cfg.aiSeconds, 55) : cfg.aiSeconds, cfg.aiKeep, asked);
    if (!reply) throw fail('unavailable', 'assistant is offline');
    send(res, 200, { reply });
  }

  // ---------- copy photos from Cloudflare (admin, once; safe to repeat) ----------
  async function importMedia(req, res) {
    const m = await memberOf(req);
    if (!m.admin) throw denied();
    const headers = { Authorization: req.headers.authorization, 'Content-Type': 'application/json' };
    const listed = await fetch(cfg.oldMedia + '/list', { headers });
    if (!listed.ok) throw fail('unavailable', 'old media service refused: ' + listed.status);
    const items = new Map((await listed.json()).items.map((i) => [i.key, i]));
    for (const { data } of store.db.prepare("SELECT data FROM docs WHERE col = 'messages' OR col LIKE 'dms/%/msgs'").all()) {
      const d = JSON.parse(data);
      for (const k of [d.imageKey, d.audioKey, d.videoKey]) if (k && !items.has(k)) items.set(k, { key: k, by: d.name, uploaded: d.at && d.at.$ts });
    }
    const todo = [...items.values()].filter((i) => media.KEY.test(i.key) && !media.has(i.key));
    const out = { found: items.size, copied: 0, failed: [] };
    for (let n = 0; n < todo.length; n += 100) {
      const part = todo.slice(n, n + 100);
      const { urls } = await (await fetch(cfg.oldMedia + '/sign', { method: 'POST', headers, body: JSON.stringify({ keys: part.map((i) => i.key) }) })).json();
      for (const i of part) {
        try {
          const r = await fetch(urls[i.key]);
          if (!r.ok) throw new Error(r.status);
          await media.save(i.key, r.body, { type: i.type || r.headers.get('content-type'), name: i.name, by: i.by, byPhone: i.byPhone, uploaded: i.uploaded ? new Date(i.uploaded).getTime() : 0 });
          out.copied++;
        } catch (e) { out.failed.push(i.key); }
      }
    }
    log('media import:', out.copied, 'copied,', out.failed.length, 'failed');
    send(res, 200, out);
  }

  // ---------- backups ----------
  function backup() {
    const dir = path.join(dataDir, 'backups'), name = new Date().toISOString().slice(0, 10) + '.db', to = path.join(dir, name);
    if (fs.existsSync(to)) return;
    store.db.prepare('VACUUM INTO ?').run(to);
    const old = fs.readdirSync(dir).filter((f) => /^\d{4}-\d\d-\d\d\.db$/.test(f)).sort().slice(0, -cfg.keepBackups);
    old.forEach((f) => fs.rmSync(path.join(dir, f)));
    log('backup saved:', name);
  }

  // ---------- website ----------
  function site(req, res, pathname) {
    const p = pathname === '/' ? '/index.html' : pathname;
    const f = path.join(cfg.webRoot, p);
    if (!PUBLIC.test(p) || p.includes('..') || !fs.existsSync(f) || !fs.statSync(f).isFile()) throw fail('not-found');
    let body = fs.readFileSync(f);
    if (p === '/js/firebase-config.js') body += '\nwindow.BACKEND = location.origin;   // served by the Aldewaniah server\n';
    // Own cache name, so phones drop files cached from the old hosting.
    if (p === '/sw.js') body = String(body).replace("const CACHE = 'aldewaniah-", "const CACHE = 'aldewaniah-home-");
    const tag = '"' + crypto.createHash('sha1').update(body).digest('base64url') + '"';
    const head = { 'Content-Type': TYPES[path.extname(p)] || 'application/octet-stream', 'Cache-Control': 'no-cache', ETag: tag, 'Content-Security-Policy': "frame-ancestors 'self'" };
    if (req.headers['if-none-match'] === tag) { res.writeHead(304, head); return res.end(); }
    res.writeHead(200, head); res.end(req.method === 'HEAD' ? undefined : body);
  }

  async function route(req, res) {
    const url = new URL(req.url, 'http://x'), p = url.pathname, at = req.method + ' ' + p;
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
    const origin = req.headers.origin;
    if (origin && cfg.origins.includes(origin)) {
      res.setHeader('Access-Control-Allow-Origin', origin); res.setHeader('Vary', 'Origin');
      res.setHeader('Access-Control-Allow-Headers', 'Authorization,Content-Type,X-File-Name,X-File-Type');
      res.setHeader('Access-Control-Allow-Methods', 'GET,POST,OPTIONS'); res.setHeader('Access-Control-Max-Age', '86400');
    }
    if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }

    switch (at) {
      case 'GET /health': return send(res, 200, { ok: true, server: 'aldewaniah' });   // the iPhone app looks for this name
      case 'GET /api/live': return live(req, res);
      case 'POST /api/watch': {
        const b = await readJson(req), c = conns.get(b.conn);
        if (!c) throw fail('not-found', 'stream closed');
        if (b.stop) c.subs.delete(b.id);
        else {
          if (c.subs.size >= 60) throw fail('resource-exhausted');
          c.subs.set(b.id, { q: b.q || {} }); refresh(c, b.id);
        }
        return send(res, 200, {});
      }
      case 'POST /api/read': { const [user, q] = [await userOf(req), await readJson(req)]; return send(res, 200, read(user, q)); }
      case 'POST /api/write': {
        const user = await userOf(req), { writes, reads } = await readJson(req);
        if (!user) throw fail('unauthenticated');
        if (!Array.isArray(writes) || !writes.length || writes.length > 500) throw fail('invalid-argument', 'bad writes');
        store.commit(writes, { reads: Array.isArray(reads) ? reads : [], check: (op, doc, before, after) => { if (!rules.allow(user, op, doc, before, after)) throw denied(); } });
        return send(res, 200, {});
      }
      case 'GET /file': case 'HEAD /file': return media.serve(req, res, url.searchParams);
      case 'GET /list': return send(res, 200, { items: media.list(originOf(req), (await memberOf(req)).admin) });
      case 'POST /sign': { await memberOf(req); return send(res, 200, { urls: media.sign(originOf(req), (await readJson(req)).keys) }); }
      case 'POST /upload': { const m = await memberOf(req); limit(m.uid, 'up', 60, 10); return send(res, 200, await media.upload(req, m, url.searchParams.get('dir'))); }
      case 'POST /delete': { if (!(await memberOf(req)).admin) throw denied(); media.remove((await readJson(req)).key); return send(res, 200, { ok: true }); }
      case 'POST /chat': return chat(req, res);
      case 'POST /notify': return send(res, 200, { ok: true });         // older apps ask; the server already did it
      case 'POST /api/import-media': return importMedia(req, res);
      case 'GET /api/copy': copy.check(req); return send(res, 200, copy.list());
      case 'GET /api/copy/file': copy.check(req); return copy.serve(res, url.searchParams.get('name') || '');
    }
    if (req.method === 'GET' || req.method === 'HEAD') return site(req, res, p);
    throw fail('not-found');
  }

  const server = http.createServer((req, res) => {
    route(req, res).catch((e) => {
      if (!e.code || !(STATUS[e.code] || e.code === 'invalid-argument')) log('error', req.method, req.url.split('?')[0], e.stack);
      if (res.headersSent) return res.destroy();
      const known = STATUS[e.code] || (e.code === 'invalid-argument' ? 400 : 0);
      if (!req.complete) res.setHeader('Connection', 'close');
      send(res, known || 500, { error: known ? e.message : 'server error', code: known ? e.code : 'internal' });
    });
  });
  server.requestTimeout = 15 * 60 * 1000;                               // slow phone uploading a long video

  let timer;
  return { server, store, cfg, dataDir, backup,
    start: () => new Promise((ok, no) => { server.once('error', no); server.listen(cfg.port, cfg.host, () => {
      backup(); timer = setInterval(() => { try { backup(); } catch (e) { log('backup failed:', e.message); } }, 3600000); ok(server.address().port); }); }),
    stop: () => new Promise((ok) => { clearInterval(timer); for (const c of conns.values()) c.res.end(); server.close(() => { store.close(); ok(); }); server.closeAllConnections(); }) };
}
module.exports = { createApp };

if (require.main === module) {
  const app = createApp();
  app.start().then((port) => console.log(`Aldewaniah server is running: http://localhost:${port}\nData folder: ${app.dataDir}`),
    (e) => { console.error('Could not start:', e.message); process.exit(1); });
  for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => app.stop().then(() => process.exit(0)));
}
