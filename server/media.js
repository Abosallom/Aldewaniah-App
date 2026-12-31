'use strict';
/* Photos, voice notes and videos — plain files in <data>/media, served through
   short-lived signed links. Same endpoints as the old Cloudflare worker. */
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { pipeline } = require('node:stream/promises');
const { Transform } = require('node:stream');
const { fail } = require('./store');

const TTL = 6 * 3600, MAX = 100 * 1024 * 1024;
const KEY = /^(gallery|chat)\/[\w][\w.\-]*$/;

module.exports = function makeMedia({ store, dir, secret }) {
  for (const d of ['gallery', 'chat']) fs.mkdirSync(path.join(dir, d), { recursive: true });
  const file = (key) => path.join(dir, ...key.split('/'));
  const info = store.db.prepare('SELECT * FROM media WHERE key = ?');
  const add = store.db.prepare('INSERT OR REPLACE INTO media (key, type, name, by, byPhone, uploaded, size) VALUES (?,?,?,?,?,?,?)');
  const sig = (key, exp) => crypto.createHmac('sha256', secret).update(key + '\n' + exp).digest('base64url');
  const link = (origin, key) => {
    const exp = Math.floor(Date.now() / 1000) + TTL;
    return `${origin}/file?key=${encodeURIComponent(key)}&exp=${exp}&sig=${sig(key, exp)}`;
  };

  /** Save a stream under `key`; the file only appears once it is complete. */
  async function save(key, stream, meta) {
    if (!KEY.test(key)) throw fail('invalid-argument', 'bad key');
    const tmp = file(key) + '.part';
    let size = 0;
    const cap = new Transform({ transform(c, _, cb) { size += c.length; cb(size > MAX ? fail('too-large', 'too large') : null, c); } });
    try {
      await pipeline(stream, cap, fs.createWriteStream(tmp));
      if (!size) throw fail('invalid-argument', 'empty');
      fs.renameSync(tmp, file(key));
    } catch (e) { fs.rmSync(tmp, { force: true }); throw e; }
    add.run(key, meta.type, meta.name || '', meta.by || '', meta.byPhone || '', meta.uploaded || Date.now(), size);
  }

  return {
    KEY, save,
    has: (key) => !!info.get(key),
    async upload(req, member, folder) {
      const type = String(req.headers['x-file-type'] || '');
      if (!/^(image|video|audio)\/[\w.+\-]+$/i.test(type)) throw fail('unsupported', 'unsupported type');
      let name = 'file';
      try { name = decodeURIComponent(req.headers['x-file-name'] || 'file'); } catch (e) { /* keep default */ }
      const safe = name.replace(/[^A-Za-z0-9_.\-]+/g, '_').slice(-80);
      const key = `${folder === 'chat' ? 'chat' : 'gallery'}/${Date.now()}_${crypto.randomBytes(9).toString('base64url')}_${safe}`;
      await save(key, req, { type, name: name.slice(0, 120), by: member.name, byPhone: member.phone });
      return { key };
    },
    sign: (origin, keys) => Object.fromEntries((Array.isArray(keys) ? keys : []).slice(0, 200)
      .filter((k) => typeof k === 'string' && KEY.test(k)).map((k) => [k, link(origin, k)])),
    list: (origin, admin) => store.db.prepare("SELECT * FROM media WHERE key LIKE 'gallery/%' ORDER BY uploaded DESC").all()
      .map((m) => ({ key: m.key, url: link(origin, m.key), type: m.type, name: m.name, by: m.by,
        byPhone: admin ? m.byPhone : '', uploaded: new Date(m.uploaded).toISOString(), size: m.size })),
    remove(key) {
      if (typeof key !== 'string' || !KEY.test(key) || !info.get(key)) throw fail('not-found');
      fs.rmSync(file(key), { force: true });
      store.db.prepare('DELETE FROM media WHERE key = ?').run(key);
    },
    /** GET /file — supports ranges, which iPhones require to play video. */
    serve(req, res, q) {
      const key = q.get('key') || '', exp = q.get('exp') || '';
      const want = Buffer.from(sig(key, exp)), got = Buffer.from(q.get('sig') || '');
      if (want.length !== got.length || !crypto.timingSafeEqual(want, got) || !(Number(exp) > Date.now() / 1000)) throw fail('permission-denied', 'link expired');
      const m = info.get(key);
      if (!m || !fs.existsSync(file(key))) throw fail('not-found');
      const size = fs.statSync(file(key)).size;
      const head = { 'Content-Type': m.type, 'Accept-Ranges': 'bytes', 'Cache-Control': 'private, max-age=21600' };
      if (!/^(image\/(?!svg)|video\/|audio\/)/i.test(m.type)) head['Content-Disposition'] = 'attachment';
      let start = 0, end = size - 1, status = 200;
      const r = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || '');
      if (r && (r[1] || r[2])) {
        if (r[1]) { start = Number(r[1]); if (r[2]) end = Math.min(end, Number(r[2])); }
        else start = Math.max(0, size - Number(r[2]));
        if (start > end) { res.writeHead(416, { 'Content-Range': `bytes */${size}` }); return res.end(); }
        status = 206; head['Content-Range'] = `bytes ${start}-${end}/${size}`;
      }
      head['Content-Length'] = end - start + 1;
      res.writeHead(status, head);
      if (req.method === 'HEAD') return res.end();
      const s = fs.createReadStream(file(key), { start, end });
      s.on('error', () => res.destroy()); res.on('close', () => s.destroy());
      s.pipe(res);
    },
  };
};
module.exports.KEY = KEY;
