/* ===========================================================
   Backend connector. When the page is served by the Aldewaniah
   server (window.BACKEND is set), firebase.firestore() talks to
   that server instead of Google — same calls, so no module has to
   know. On GitHub Pages window.BACKEND is unset and this file does
   nothing.  Login (firebase.auth) is unchanged.
   =========================================================== */
(function () {
  const BASE = window.BACKEND;
  if (!BASE || !window.firebase) return;

  /* ---------- values ---------- */
  class Timestamp {
    constructor(seconds, nanoseconds) { this.seconds = seconds; this.nanoseconds = nanoseconds; }
    static fromMillis(ms) { return new Timestamp(Math.floor(ms / 1000), Math.round((((ms % 1000) + 1000) % 1000) * 1e6)); }
    static fromDate(d) { return Timestamp.fromMillis(d.getTime()); }
    static now() { return Timestamp.fromMillis(Date.now()); }
    toMillis() { return this.seconds * 1000 + this.nanoseconds / 1e6; }
    toDate() { return new Date(this.toMillis()); }
  }
  class Op { constructor(o) { this.o = o; } }
  const FieldValue = {
    serverTimestamp: () => new Op({ $op: 'now' }),
    delete: () => new Op({ $op: 'delete' }),
    increment: (n) => new Op({ $op: 'inc', n: n }),
    arrayUnion: (...v) => new Op({ $op: 'union', v: v.map(pack) }),
    arrayRemove: (...v) => new Op({ $op: 'remove', v: v.map(pack) })
  };
  function pack(v) {
    if (v instanceof Op) return v.o;
    if (v instanceof Timestamp) return { $ts: v.toMillis() };
    if (v instanceof Date) return { $ts: v.getTime() };
    if (Array.isArray(v)) return v.map(pack);
    if (v && typeof v === 'object') {
      const out = {};
      Object.keys(v).forEach((k) => { if (v[k] !== undefined) out[k] = pack(v[k]); });
      return out;
    }
    return v;
  }
  function unpack(v) {
    if (Array.isArray(v)) return v.map(unpack);
    if (v && typeof v === 'object') {
      if ('$ts' in v) return Timestamp.fromMillis(v.$ts);
      const out = {};
      Object.keys(v).forEach((k) => { out[k] = unpack(v[k]); });
      return out;
    }
    return v;
  }

  /* ---------- talking to the server ---------- */
  function error(code, message) { const e = new Error(message || code); e.code = code; return e; }
  async function headers() {
    const h = { 'Content-Type': 'application/json' };
    let user = null;
    try { user = firebase.auth().currentUser; } catch (e) {}
    if (user) h.Authorization = 'Bearer ' + await user.getIdToken();
    return h;
  }
  async function post(path, body) {
    let res;
    const h = await headers();
    try { res = await fetch(BASE + path, { method: 'POST', headers: h, body: JSON.stringify(body) }); }
    catch (e) { throw error('unavailable', 'offline'); }
    const j = await res.json().catch(() => ({}));
    if (!res.ok) throw error(j.code || 'internal', j.error);
    return j;
  }

  /* ---------- live stream (one per device) ---------- */
  const subs = new Map();
  let nextId = 1, conn = null, turn = 0, abort = null, started = false;

  function start() {
    if (started) return;
    started = true;
    // Fires once at startup (signed in or not), then on every login/logout.
    try { firebase.auth().onAuthStateChanged(() => { connect(0); }); } catch (e) { connect(0); }
    window.addEventListener('online', () => { if (!conn) connect(0); });
    document.addEventListener('visibilitychange', () => { if (!document.hidden && !conn) connect(0); });
  }
  async function connect(tries) {
    const mine = ++turn;
    conn = null;
    if (abort) abort.abort();
    abort = new AbortController();
    try {
      const h = await headers();
      if (mine !== turn) return;
      const res = await fetch(BASE + '/api/live', { headers: h, signal: abort.signal, cache: 'no-store' });
      if (!res.ok) throw error('unavailable');
      const reader = res.body.getReader(), text = new TextDecoder();
      let buf = '';
      for (;;) {
        const part = await reader.read();
        if (part.done || mine !== turn) break;
        buf += text.decode(part.value, { stream: true });
        const events = buf.split('\n\n');
        buf = events.pop();
        events.forEach((ev) => { if (ev.startsWith('data: ')) { tries = 0; receive(JSON.parse(ev.slice(6))); } });
      }
    } catch (e) { /* fall through to reconnect */ }
    if (mine !== turn) return;
    conn = null;
    setTimeout(() => { if (mine === turn) connect(tries + 1); }, Math.min(30000, 500 * Math.pow(2, tries)) * (0.7 + Math.random() * 0.6));
  }
  function receive(msg) {
    if (msg.conn) { conn = msg.conn; subs.forEach((s, id) => watch(id, s)); return; }
    const s = subs.get(msg.id);
    if (!s) return;
    if (msg.error) { subs.delete(msg.id); if (s.fail) s.fail(error(msg.error)); return; }
    s.next(msg);
  }
  function watch(id, s) { if (conn) post('/api/watch', { conn: conn, id: id, q: s.q }).catch(() => {}); }
  function listen(q, next, failed) {
    start();
    const id = nextId++, s = { q: q, next: next, fail: failed };
    subs.set(id, s);
    watch(id, s);
    return () => { if (subs.delete(id) && conn) post('/api/watch', { conn: conn, id: id, stop: true }).catch(() => {}); };
  }
  const callbacks = (a) => (a[0] && typeof a[0] === 'object' ? (a[0].next || a[0].error ? [a[0].next, a[0].error] : [a[1], a[2]]) : [a[0], a[1]]);

  /* ---------- references & snapshots ---------- */
  function docSnap(ref, data) {
    return { id: ref.id, ref: ref, exists: data != null, metadata: { hasPendingWrites: false, fromCache: false },
      data: () => (data == null ? undefined : unpack(data)),
      get: (f) => f.split('.').reduce((o, k) => (o == null ? undefined : o[k]), data == null ? undefined : unpack(data)) };
  }
  function querySnap(col, rows, before) {
    const docs = rows.map((r) => docSnap(new Doc(col + '/' + r.id), r.data));
    return { docs: docs, size: docs.length, empty: !docs.length, metadata: { hasPendingWrites: false, fromCache: false },
      forEach: (fn) => docs.forEach((d) => fn(d)),
      docChanges: () => {
        const old = new Map((before || []).map((r) => [r.id, r])), out = [];
        rows.forEach((r, i) => {
          const o = old.get(r.id);
          old.delete(r.id);
          if (!o) out.push({ type: 'added', doc: docs[i] });
          else if (o.v !== r.v) out.push({ type: 'modified', doc: docs[i] });
        });
        old.forEach((r) => out.push({ type: 'removed', doc: docSnap(new Doc(col + '/' + r.id), r.data) }));
        return out;
      } };
  }
  const write = (writes, reads) => post('/api/write', { writes: writes, reads: reads || [] }).then(() => {});
  const setOp = (ref, data, opt) => ({ op: 'set', path: ref.path, data: pack(data), merge: !!(opt && opt.merge) });
  const updateOp = (ref, data) => ({ op: 'update', path: ref.path, data: pack(data) });
  const deleteOp = (ref) => ({ op: 'delete', path: ref.path });

  class Doc {
    constructor(path) { this.path = path; this.id = path.split('/').pop(); }
    collection(name) { return new Query(this.path + '/' + name); }
    get() { return post('/api/read', { path: this.path }).then((r) => docSnap(this, r.data)); }
    set(data, opt) { return write([setOp(this, data, opt)]); }
    update(data) { return write([updateOp(this, data)]); }
    delete() { return write([deleteOp(this)]); }
    onSnapshot(...a) {
      const cb = callbacks(a);
      return listen({ path: this.path }, (m) => cb[0](docSnap(this, m.data)), cb[1]);
    }
  }
  class Query {
    constructor(col, q) { this.path = col; this.id = col.split('/').pop(); this.q = Object.assign({ col: col, where: [] }, q); }
    _with(q) { return new Query(this.path, Object.assign({}, this.q, q)); }
    where(f, op, v) { return this._with({ where: this.q.where.concat([[f, op, pack(v)]]) }); }
    orderBy(f, dir) { return this._with({ order: [f, dir || 'asc'] }); }
    limit(n) { return this._with({ limit: n }); }
    get() { return post('/api/read', this.q).then((r) => querySnap(this.path, r.docs)); }
    onSnapshot(...a) {
      const cb = callbacks(a);
      let before = null;
      return listen(this.q, (m) => { const s = querySnap(this.path, m.docs, before); before = m.docs; cb[0](s); }, cb[1]);
    }
    doc(id) {
      if (id === undefined) {
        const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
        id = Array.from(crypto.getRandomValues(new Uint8Array(20)), (n) => abc[n % 62]).join('');
      }
      return new Doc(this.path + '/' + id);
    }
    add(data) { const ref = this.doc(); return ref.set(data).then(() => ref); }
  }

  function batch() {
    const w = [];
    const b = { set: (r, d, o) => { w.push(setOp(r, d, o)); return b; }, update: (r, d) => { w.push(updateOp(r, d)); return b; },
      delete: (r) => { w.push(deleteOp(r)); return b; }, commit: () => (w.length ? write(w) : Promise.resolve()) };
    return b;
  }
  /* Optimistic: the server refuses the write if anything we read has changed. */
  async function runTransaction(fn) {
    for (let tries = 0; ; tries++) {
      const reads = [], w = [];
      const tx = {
        get: async (ref) => { const r = await post('/api/read', { path: ref.path }); reads.push({ path: ref.path, v: r.v }); return docSnap(ref, r.data); },
        set: (r, d, o) => { w.push(setOp(r, d, o)); return tx; }, update: (r, d) => { w.push(updateOp(r, d)); return tx; },
        delete: (r) => { w.push(deleteOp(r)); return tx; } };
      const result = await fn(tx);
      try { if (w.length) await write(w, reads); return result; }
      catch (e) {
        if (e.code !== 'aborted' || tries >= 4) throw e;
        await new Promise((ok) => setTimeout(ok, 40 * Math.pow(2, tries) * (0.5 + Math.random())));
      }
    }
  }

  const db = { collection: (p) => new Query(p), doc: (p) => new Doc(p), batch: batch, runTransaction: runTransaction,
    settings() {}, enablePersistence: () => Promise.resolve() };
  firebase.firestore = Object.assign(function () { start(); return db; }, { FieldValue: FieldValue, Timestamp: Timestamp });
})();
