'use strict';
/* Document store on one SQLite file. Keeps the exact collection/document shapes
   the apps already use, so no screen has to change.
   Special values inside documents:
     {"$ts": ms}                      a timestamp
     {"$op": "now"|"inc"|"union"|"remove"|"delete", ...}   (writes only)          */
const { DatabaseSync } = require('node:sqlite');

const fail = (code, message) => Object.assign(new Error(message || code), { code });
const isMap = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const isPlainMap = (v) => isMap(v) && !('$ts' in v) && !('$op' in v);
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const DELETE = Symbol('delete');

/** Reject anything that isn't plain document data before it gets near the DB. */
function validate(v, depth = 0) {
  if (depth > 20) throw fail('invalid-argument', 'nested too deep');
  if (Array.isArray(v)) return v.forEach((x) => validate(x, depth + 1));
  if (!isMap(v)) return;
  if ('$ts' in v) {
    if (!Number.isFinite(v.$ts) || Object.keys(v).length !== 1) throw fail('invalid-argument', 'bad timestamp');
    return;
  }
  if ('$op' in v) {
    const ok = { now: true, delete: true, inc: Number.isFinite(v.n), union: Array.isArray(v.v), remove: Array.isArray(v.v) }[v.$op];
    if (!ok) throw fail('invalid-argument', 'bad operation');
    return (v.v || []).forEach((x) => validate(x, depth + 1));
  }
  for (const k of Object.keys(v)) {
    if (k === '__proto__' || k.startsWith('$')) throw fail('invalid-argument', 'bad field name');
    validate(v[k], depth + 1);
  }
}

function resolve(v, old, now) {
  if (Array.isArray(v)) return v.map((x) => resolve(x, undefined, now));
  if (!isMap(v) || '$ts' in v) return v;
  if ('$op' in v) {
    const list = Array.isArray(old) ? old : [];
    switch (v.$op) {
      case 'now': return { $ts: now };
      case 'inc': return (typeof old === 'number' ? old : 0) + v.n;
      case 'union': return list.concat(v.v.filter((x, i) => !list.some((y) => same(x, y)) && v.v.findIndex((y) => same(x, y)) === i));
      case 'remove': return list.filter((x) => !v.v.some((y) => same(x, y)));
      default: return DELETE;
    }
  }
  const out = {};
  for (const k of Object.keys(v)) put(out, k, resolve(v[k], undefined, now));
  return out;
}
function put(obj, k, v) { if (v === DELETE) delete obj[k]; else obj[k] = v; }

function mergeInto(target, data, now) {
  for (const k of Object.keys(data)) {
    const v = data[k];
    if (isPlainMap(v) && Object.keys(v).length) target[k] = mergeInto(isPlainMap(target[k]) ? target[k] : {}, v, now);
    else put(target, k, resolve(v, target[k], now));
  }
  return target;
}

function applyWrite(w, before, now) {
  if (w.op === 'delete') return null;
  if (w.op === 'update') {
    if (!before) throw fail('not-found', 'no document to update');
    const out = structuredClone(before);
    for (const key of Object.keys(w.data)) {
      const parts = key.split('.');
      if (parts.some((p) => !p || p === '__proto__')) throw fail('invalid-argument', 'bad field path');
      let o = out;
      for (const p of parts.slice(0, -1)) o = isPlainMap(o[p]) ? o[p] : (o[p] = {});
      const last = parts.at(-1);
      put(o, last, resolve(w.data[key], o[last], now));
    }
    return out;
  }
  return mergeInto(w.merge && before ? structuredClone(before) : {}, w.data, now);
}

/** "a/b" -> ["a","b"]; documents have an even number of parts, collections odd. */
function segments(path, parity) {
  const seg = typeof path === 'string' ? path.split('/') : [];
  if (!seg.length || seg.length > 6 || seg.length % 2 !== parity || seg.some((s) => !s || s.length > 300)) throw fail('invalid-argument', 'bad path');
  return seg;
}
const jsonPath = (field) => {
  if (typeof field !== 'string' || !/^[\w.\-]+$/.test(field)) throw fail('invalid-argument', 'bad field');
  return '$' + field.split('.').map((s) => `."${s}"`).join('');
};

class Store {
  constructor(file) {
    this.db = new DatabaseSync(file);
    this.db.exec(`
      PRAGMA journal_mode = WAL; PRAGMA synchronous = FULL; PRAGMA busy_timeout = 3000;
      CREATE TABLE IF NOT EXISTS docs (
        path TEXT PRIMARY KEY, col TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, v INTEGER NOT NULL);
      CREATE INDEX IF NOT EXISTS docs_col ON docs (col);
      CREATE TABLE IF NOT EXISTS media (
        key TEXT PRIMARY KEY, type TEXT, name TEXT, by TEXT, byPhone TEXT, uploaded INTEGER, size INTEGER);`);
    this._get = this.db.prepare('SELECT data, v FROM docs WHERE path = ?');
    this._put = this.db.prepare(`INSERT INTO docs (path, col, id, data, v) VALUES (?,?,?,?,?)
      ON CONFLICT (path) DO UPDATE SET data = excluded.data, v = excluded.v`);
    this._del = this.db.prepare('DELETE FROM docs WHERE path = ?');
    this.v = this.db.prepare('SELECT COALESCE(MAX(v), 0) AS v FROM docs').get().v + Date.now(); // never reuse a version
    this.clock = 0;
    this.listeners = [];
  }
  close() { this.db.close(); }
  now() { return (this.clock = Math.max(Date.now(), this.clock + 1)); }   // strictly increasing: fair ordering

  row(path) { const r = this._get.get(path); return r ? { data: JSON.parse(r.data), v: r.v } : { data: null, v: 0 }; }
  get(path) { return this.row(path).data; }

  query({ col, where = [], order, limit }) {
    segments(col, 1);
    let sql = 'SELECT id, data, v FROM docs WHERE col = ?';
    const args = [col];
    for (const [field, op, value] of where) {
      const p = jsonPath(field);
      const val = typeof value === 'boolean' ? Number(value) : value;
      if (val === null || !['string', 'number'].includes(typeof val)) throw fail('invalid-argument', 'bad filter');
      if (op === '==') { sql += ' AND json_extract(data, ?) = ?'; args.push(p, val); }
      else if (op === 'array-contains') { sql += ' AND EXISTS (SELECT 1 FROM json_each(data, ?) WHERE value = ?)'; args.push(p, val); }
      else throw fail('invalid-argument', 'unsupported filter ' + op);
    }
    if (order) {
      const p = jsonPath(order[0]), dir = order[1] === 'desc' ? 'DESC' : 'ASC';
      sql += ` AND json_type(data, ?) IS NOT NULL ORDER BY COALESCE(json_extract(data, ?), json_extract(data, ?)) ${dir}, id ${dir}`;
      args.push(p, p + '."$ts"', p);
    } else sql += ' ORDER BY id';
    if (limit != null) { sql += ' LIMIT ?'; args.push(Math.max(1, Math.min(1000, Math.floor(Number(limit)) || 1))); }
    return this.db.prepare(sql).all(...args).map((r) => ({ id: r.id, data: JSON.parse(r.data), v: r.v }));
  }

  /** Apply all writes or none. `reads` are the versions a transaction saw;
      `check(op, path, before, after)` must throw to refuse a write. */
  commit(writes, { reads = [], check } = {}) {
    const events = [];
    this.db.exec('BEGIN IMMEDIATE');
    try {
      for (const r of reads) if (this.row(r.path).v !== r.v) throw fail('aborted', 'changed by someone else');
      const now = this.now();
      for (const w of writes) {
        const seg = segments(w.path, 0);
        if (!['set', 'update', 'delete'].includes(w.op)) throw fail('invalid-argument', 'bad write');
        if (w.op !== 'delete') { if (!isPlainMap(w.data)) throw fail('invalid-argument', 'bad data'); validate(w.data); }
        const before = this.get(w.path);
        if (w.op === 'delete' && !before) continue;
        const after = applyWrite(w, before, now);
        if (check) check(after === null ? 'delete' : before ? 'update' : 'create', w.path, before, after);
        if (after === null) this._del.run(w.path);
        else {
          const json = JSON.stringify(after);
          if (json.length > 1048576) throw fail('invalid-argument', 'document too large');
          this._put.run(w.path, seg.slice(0, -1).join('/'), seg.at(-1), json, ++this.v);
        }
        events.push({ path: w.path, col: seg.slice(0, -1).join('/'), before, after });
      }
      this.db.exec('COMMIT');
    } catch (e) { this.db.exec('ROLLBACK'); throw e; }
    if (events.length) for (const fn of this.listeners) fn(events);
  }
}
module.exports = { Store, fail, segments };
