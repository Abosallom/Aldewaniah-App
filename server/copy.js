'use strict';
/* Lets the home PC fetch a full copy of the data (see pc-link.js). Works only through
   the private link and with the key in <data>/pc-key; to anyone else it doesn't exist. */
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { fail } = require('./store');
const { KEY } = require('./media');

module.exports = function makeCopy({ store, dataDir }) {
  const keyFile = path.join(dataDir, 'pc-key'), snapshot = path.join(dataDir, 'backups', 'latest.db');
  if (!fs.existsSync(keyFile)) fs.writeFileSync(keyFile, crypto.randomBytes(32).toString('hex'), { mode: 0o600 });
  const hash = (s) => crypto.createHash('sha256').update(s).digest();
  const want = hash('Bearer ' + fs.readFileSync(keyFile, 'utf8').trim());
  return {
    check(req) {
      const h = req.headers, outside = h['cf-connecting-ip'] || h['cf-ray'] || h['x-forwarded-for'] || h['x-forwarded-proto'];
      if (outside || !crypto.timingSafeEqual(want, hash(h.authorization || ''))) throw fail('not-found');
    },
    /** Takes a fresh, consistent snapshot of the database and lists everything there is to copy. */
    list() {
      const tmp = snapshot + '.part';
      fs.rmSync(tmp, { force: true });
      store.db.prepare('VACUUM INTO ?').run(tmp);
      fs.renameSync(tmp, snapshot);
      return { db: { size: fs.statSync(snapshot).size, sha256: hash(fs.readFileSync(snapshot)).toString('hex') },
        media: store.db.prepare('SELECT key, size FROM media').all() };
    },
    serve(res, name) {
      const f = name === 'db' ? snapshot : KEY.test(name) ? path.join(dataDir, 'media', ...name.split('/')) : '';
      if (!f || !fs.existsSync(f)) throw fail('not-found');
      res.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Content-Length': fs.statSync(f).size, 'Cache-Control': 'no-store' });
      fs.createReadStream(f).on('error', () => res.destroy()).pipe(res);
    },
  };
};
