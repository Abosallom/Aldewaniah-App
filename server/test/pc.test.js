'use strict';
const test = require('node:test'), assert = require('node:assert/strict'), fs = require('node:fs'), os = require('node:os'), path = require('node:path');
const { boot, T } = require('./helpers');
const { copyHome } = require('../pc-link');
const { createApp } = require('../server');
const J = (o, status = 200) => new Response(JSON.stringify(o), { status });
const quiet = { log() {} };
const home = (t) => { const d = fs.mkdtempSync(path.join(os.tmpdir(), 'aldw-copy-')); t.after(() => fs.rmSync(d, { recursive: true, force: true })); return d; };
const photo = (s, text) => s.post('/upload?dir=chat', Buffer.from(text), T.sara, { 'X-File-Type': 'image/jpeg', 'X-File-Name': 'a.jpg' });

test('the PC answers when it is on; the small model takes over when it is off or stuck', async (t) => {
  let pc = 'on'; const asked = [];
  const s = await boot({ pcAi: { url: 'http://pc', model: 'big' }, aiUrl: 'http://here', aiModel: 'small', aiTokens: 220, aiKeep: -1, fetch: async (u, o) => {
    if (u.startsWith('http://pc') && pc === 'off') throw new Error('refused');
    if (u.endsWith('/api/version')) return J({});
    if (u.startsWith('http://pc') && pc === 'broken') return J({ error: 'no model' }, 500);
    const q = JSON.parse(o.body); asked.push(q); return J({ message: { content: q.model } });
  } }); t.after(() => s.stop());
  const ask = async () => (await s.post('/chat', { messages: [{ role: 'user', content: 'hi' }] }, T.sara)).reply;
  assert.equal(await ask(), 'big'); assert.equal(asked[0].options.num_predict, 700);
  pc = 'off'; assert.equal(await ask(), 'small'); assert.deepEqual([asked[1].options.num_predict, asked[1].keep_alive], [220, -1]);
  pc = 'on'; assert.equal(await ask(), 'small', 'gives a PC that just failed a minute of rest');
  t.mock.timers.enable({ apis: ['Date'], now: Date.now() + 61000 }); assert.equal(await ask(), 'big'); pc = 'broken'; assert.equal(await ask(), 'small');
});

test('nobody but the PC can fetch the copy', async (t) => {
  const s = await boot(); t.after(() => s.stop());
  const key = fs.readFileSync(path.join(s.dataDir, 'pc-key'), 'utf8');
  const get = async (p, h) => (await fetch(s.base + p, { headers: h })).status;
  assert.equal(fs.statSync(path.join(s.dataDir, 'pc-key')).mode & 0o77, 0);
  for (const p of ['/api/copy', '/api/copy/file?name=db']) {
    for (const h of [{}, { Authorization: 'Bearer ' }, { Authorization: 'Bearer ' + T.admin }, { Authorization: 'Bearer ' + key, 'cf-connecting-ip': '1.1.1.1' }, { Authorization: 'Bearer ' + key, 'x-forwarded-for': '1.1.1.1' }]) assert.equal(await get(p, h), 404);
  }
  const ok = { Authorization: 'Bearer ' + key }; assert.equal(await get('/api/copy', ok), 200);
  for (const n of ['pc-key', '../pc-key', 'chat/../../pc-key', 'chat/..', 'media-secret', '']) assert.equal(await get('/api/copy/file?name=' + encodeURIComponent(n), ok), 404);
});

test('the copy is complete, repeats cheaply, keeps deletions 30 days, and can run the app', async (t) => {
  const s = await boot(), dir = home(t); t.after(() => s.stop());
  const opt = { base: s.base, copyKey: fs.readFileSync(path.join(s.dataDir, 'pc-key'), 'utf8'), dir, ...quiet };
  const a = await photo(s, 'first'), b = await photo(s, 'second'); s.set('messages/1', { text: 'مرحبا', uid: 'S' });
  assert.deepEqual([(await copyHome(opt)).copied, (await copyHome(opt)).copied], [2, 0]);
  await s.post('/delete', { key: a.key }, T.admin); s.set('messages/2', { text: 'later', uid: 'S' });
  const file = path.join(dir, 'media', a.key), DAY = 86400000;
  await copyHome(opt); assert.ok(fs.existsSync(file));
  await copyHome({ ...opt, now: Date.now() + 31 * DAY }); assert.ok(!fs.existsSync(file)); assert.ok(fs.existsSync(path.join(dir, 'media', b.key)));
  const spare = createApp({ dataDir: dir, port: 0, ...quiet }); await spare.start(); t.after(() => spare.stop());
  assert.equal(spare.store.get('messages/1').text, 'مرحبا'); assert.equal(spare.store.get('messages/2').text, 'later'); assert.equal(spare.store.get('members/+966500000002').name, 'Sara');
});

test('a bad download never replaces the last good copy', async (t) => {
  const s = await boot(), dir = home(t); t.after(() => s.stop());
  const opt = { base: s.base, copyKey: fs.readFileSync(path.join(s.dataDir, 'pc-key'), 'utf8'), dir, ...quiet };
  await copyHome(opt); const good = fs.readFileSync(path.join(dir, 'aldewaniah.db'));
  const real = globalThis.fetch; t.after(() => { globalThis.fetch = real; });
  globalThis.fetch = async (u, o) => String(u).includes('name=db') ? new Response('half a file') : real(u, o);
  await assert.rejects(copyHome(opt), /damaged/); assert.deepEqual(fs.readFileSync(path.join(dir, 'aldewaniah.db')), good);
  globalThis.fetch = real; await assert.rejects(copyHome({ ...opt, copyKey: 'wrong' }), /404/);
});
