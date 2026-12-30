'use strict';
/* Copies everything out of Firebase into the local database (Firebase is only
   read, never changed).
     node server/import.js              first copy
     node server/import.js --replace    throw away the local copy and take a fresh one
   Needs <data>/service-account.json. Stop the server first. */
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { Store } = require('./store');
const NESTED = ['msgs', 'priv', 'buzzes'];

function value(v) {
  const [type, x] = Object.entries(v)[0];
  switch (type) {
    case 'nullValue': return null;
    case 'integerValue': case 'doubleValue': return Number(x);
    case 'timestampValue': return { $ts: Date.parse(x) };
    case 'arrayValue': return (x.values || []).map(value);
    case 'mapValue': return fields(x.fields);
    case 'geoPointValue': return { latitude: x.latitude || 0, longitude: x.longitude || 0 };
    default: return x;                                    // string, boolean, reference, bytes
  }
}
const fields = (f = {}) => Object.fromEntries(Object.entries(f).map(([k, v]) => [k, value(v)]));

async function importAll({ dataDir, replace = false, fetch = globalThis.fetch, log = console.log }) {
  const sa = JSON.parse(fs.readFileSync(path.join(dataDir, 'service-account.json'), 'utf8'));
  const b = (o) => Buffer.from(JSON.stringify(o)).toString('base64url'), now = Math.floor(Date.now() / 1000);
  const body = b({ alg: 'RS256', typ: 'JWT' }) + '.' + b({ iss: sa.client_email, iat: now, exp: now + 3600, aud: 'https://oauth2.googleapis.com/token', scope: 'https://www.googleapis.com/auth/datastore' });
  const jwt = body + '.' + crypto.sign('RSA-SHA256', Buffer.from(body), sa.private_key).toString('base64url');
  const ask = async (url, init) => { const r = await fetch(url, init); if (!r.ok) throw new Error(`${r.status} from ${new URL(url).host}: ${(await r.text()).slice(0, 200)}`); return r.json(); };
  const { access_token } = await ask('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: 'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=' + jwt });
  const root = `https://firestore.googleapis.com/v1/projects/${sa.project_id}/databases/(default)/documents`;
  const headers = { Authorization: 'Bearer ' + access_token, 'Content-Type': 'application/json' };
  const post = (url, x) => ask(url, { method: 'POST', headers, body: JSON.stringify(x) });

  // 1. Download everything first — nothing local changes if this fails half-way.
  const docs = [], keep = (d) => docs.push({ op: 'set', path: d.name.split('/documents/')[1], data: fields(d.fields) });
  let page;
  do {
    const r = await post(root + ':listCollectionIds', { pageSize: 100, pageToken: page });
    for (const col of r.collectionIds || []) {
      let next = '';
      do {
        const j = await ask(`${root}/${encodeURIComponent(col)}?pageSize=300${next && '&pageToken=' + encodeURIComponent(next)}`, { headers });
        (j.documents || []).forEach(keep);
        next = j.nextPageToken || '';
      } while (next);
    }
    page = r.nextPageToken;
  } while (page);
  for (const id of NESTED)
    for (const r of await post(root + ':runQuery', { structuredQuery: { from: [{ collectionId: id, allDescendants: true }] } })) if (r.document) keep(r.document);

  // 2. Save it in one go, after a safety copy of what was there.
  const store = new Store(path.join(dataDir, 'aldewaniah.db'));
  try {
    const have = store.db.prepare('SELECT COUNT(*) AS n FROM docs').get().n;
    if (have && !replace) throw new Error(`The local database already has ${have} documents. Use --replace to start over from Firebase.`);
    if (have) {
      fs.mkdirSync(path.join(dataDir, 'backups'), { recursive: true });
      store.db.prepare('VACUUM INTO ?').run(path.join(dataDir, 'backups', `before-import-${Date.now()}.db`));
    }
    const gone = have ? store.db.prepare('SELECT path FROM docs').all().map((r) => ({ op: 'delete', path: r.path })) : [];
    if (docs.length) store.commit([...gone, ...docs]);
    const counts = Object.fromEntries(store.db.prepare("SELECT CASE WHEN col LIKE '%/%' THEN substr(col, 1, instr(col, '/')) || '…' ELSE col END AS c, COUNT(*) AS n FROM docs GROUP BY c ORDER BY c").all().map((r) => [r.c, r.n]));
    log(counts);
    return { downloaded: docs.length, counts };
  } finally { store.close(); }
}
module.exports = { importAll };

if (require.main === module) (async () => {
  const dataDir = process.env.ALDEWANIAH_DATA || path.join(os.homedir(), 'AldewaniahData');
  if (await fetch('http://127.0.0.1:8787/health').then((r) => r.ok, () => false)) throw new Error('Stop the server first.');
  const r = await importAll({ dataDir, replace: process.argv.includes('--replace') });
  console.log(`Copied ${r.downloaded} documents. Next: start the server, sign in as admin, and import the photos.`);
})().catch((e) => { console.error('Import failed:', e.message); process.exit(1); });
