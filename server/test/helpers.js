'use strict';
const fs = require('node:fs'), os = require('node:os'), path = require('node:path'), crypto = require('node:crypto');
const { createApp } = require('../server');
const pair = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const pem = pair.publicKey.export({ type: 'spki', format: 'pem' });
const b = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function token(uid, phone, over = {}, key = pair.privateKey, alg = 'RS256') {
  const now = Math.floor(Date.now() / 1000);
  const body = b({ alg, kid: 'k1' }) + '.' + b({ sub: uid, phone_number: phone, aud: 'proj', iss: 'https://securetoken.google.com/proj', iat: now, exp: now + 3600, ...over });
  return body + '.' + crypto.sign('RSA-SHA256', Buffer.from(body), key).toString('base64url');
}
const P = { admin: '+966500000001', sara: '+966500000002', omar: '+966500000003', new: '+966500000009', helper: '+966500000004' };
const T = { admin: token('A', P.admin), sara: token('S', P.sara), omar: token('O', P.omar), new: token('N', P.new), helper: token('H', P.helper) };
async function boot(options = {}) {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'aldw-'));
  if (options.serviceAccount) fs.writeFileSync(path.join(dataDir, 'service-account.json'), JSON.stringify({ client_email: 'x@y', project_id: 'proj', private_key: pair.privateKey.export({ type: 'pkcs8', format: 'pem' }) }));
  const app = createApp({ dataDir, port: 0, project: 'proj', certs: { k1: pem }, log() {}, ...options });
  const set = (path, data) => app.store.commit([{ op: 'set', path, data }]);
  set('members/' + P.admin, { name: 'Admin', status: 'approved', admin: true });
  set('members/' + P.sara, { name: 'Sara', status: 'approved' });
  set('members/' + P.omar, { name: 'Omar', approved: true });
  set('members/' + P.helper, { name: 'Helper', status: 'approved', perms: { requests: true } });
  for (const [u, p] of [['A', P.admin], ['S', P.sara], ['O', P.omar]]) set('uidmap/' + p, { uid: u });
  const base = 'http://127.0.0.1:' + await app.start();
  const post = async (url, body, tok, headers = {}) => {
    const r = await fetch(base + url, { method: 'POST', headers: { ...(tok && { Authorization: 'Bearer ' + tok }), ...headers }, body: typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body) });
    return { status: r.status, ...(await r.json()) };
  };
  return { app, base, set, post, dataDir, get: (p) => app.store.get(p),
    read: (q, tok) => post('/api/read', q, tok), write: (w, tok, reads) => post('/api/write', { writes: [].concat(w), reads }, tok),
    stop: async () => { await app.stop(); fs.rmSync(dataDir, { recursive: true, force: true }); } };
}
module.exports = { boot, token, T, P, pair, pem };
