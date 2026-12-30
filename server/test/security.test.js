'use strict';
const { test, before, after } = require('node:test'), assert = require('node:assert'), crypto = require('node:crypto');
const { boot, token, T, P } = require('./helpers');
let s; before(async () => { s = await boot(); }); after(() => s.stop());
const yes = (r) => assert.equal(r.status, 200, JSON.stringify(r)), no = (r, code = 403) => assert.equal(r.status, code, JSON.stringify(r));
const set = (path, data, merge) => ({ op: 'set', path, data, merge }), upd = (path, data) => ({ op: 'update', path, data }), del = (path) => ({ op: 'delete', path });

test('forged, expired or foreign logins are refused', async () => {
  const other = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey, q = { col: 'messages' };
  const [h, p, sig] = T.sara.split('.'), evil = Buffer.from(JSON.stringify({ ...JSON.parse(Buffer.from(p, 'base64url')), phone_number: P.admin })).toString('base64url');
  for (const bad of [undefined, 'x', 'a.b.c', token('A', P.admin, {}, other), token('A', P.admin, { exp: 1 }), token('A', P.admin, { aud: 'zzz' }),
    token('A', P.admin, { iss: 'https://evil' }), token('A', P.admin, {}, undefined, 'none'), `${h}.${evil}.${sig}`]) no(await s.read(q, bad));
  yes(await s.read(q, T.sara));
});
test('a newcomer cannot approve themselves', async () => {
  const me = 'members/' + P.new;
  for (const extra of [{ status: 'approved' }, { status: 'pending', approved: true }, { status: 'pending', admin: true }, { status: 'pending', perms: { requests: true } }])
    no(await s.write(set(me, { name: 'x', ...extra }), T.new));
  no(await s.write(set('members/+966511111111', { name: 'x', status: 'pending' }), T.new));
  yes(await s.write(set(me, { name: 'x', status: 'pending', createdAt: { $op: 'now' } }), T.new));
  for (const w of [upd(me, { status: 'approved' }), set(me, { approved: true }, true)]) no(await s.write(w, T.new));
  for (const col of ['messages', 'directory', 'checkins', 'polls', 'members', 'dms']) no(await s.read({ col }, T.new));
  yes(await s.read({ path: me }, T.new)); no(await s.read({ path: 'members/' + P.admin }, T.new));
});
test('helpers can accept requests but not hand out power', async () => {
  s.set('members/+966500000010', { name: 'q', status: 'pending' });
  no(await s.write(upd('members/+966500000010', { status: 'approved', admin: true }), T.helper));
  no(await s.write(upd('members/+966500000010', { status: 'approved', perms: { requests: true } }), T.helper));
  yes(await s.write(upd('members/+966500000010', { status: 'approved' }), T.helper));
  no(await s.write(upd('members/' + P.sara, { name: 'z' }), T.helper));
  no(await s.write(upd('members/' + P.helper, { admin: true }), T.helper));
  yes(await s.write(set('members/+966500000011', { name: 'added', status: 'approved' }), T.admin));
});
test('private messages are private, even from admins', async () => {
  yes(await s.write([set('dms/O_S', { members: ['O', 'S'], names: { O: 'Omar' } }, true)], T.omar));
  yes(await s.write(set('dms/O_S/msgs/1', { uid: 'O', text: 'سر', at: { $op: 'now' } }), T.omar));
  yes(await s.read({ col: 'dms/O_S/msgs' }, T.sara));
  for (const t of [T.admin, T.helper]) { no(await s.read({ col: 'dms/O_S/msgs' }, t)); no(await s.read({ path: 'dms/O_S' }, t)); no(await s.read({ path: 'dms/O_S/msgs/1' }, t)); }
  assert.deepEqual((await s.read({ col: 'dms' }, T.admin)).docs, []);
  no(await s.write(set('dms/O_S/msgs/2', { uid: 'O', text: 'fake' }), T.sara));             // as someone else
  no(await s.write(set('dms/O_S/msgs/2', { uid: 'S', admin: true, text: 'x' }), T.sara));    // fake official mark
  no(await s.write(set('dms/O_S', { admins: { S: true } }, true), T.sara));
  no(await s.write(upd('dms/O_S', { members: ['A', 'S'] }), T.sara));
  no(await s.write(set('dms/O_S', { members: ['A', 'H'] }), T.admin));
  no(await s.write(set('dms/A_O', { members: ['A', 'O'], admins: { A: true } }), T.omar));
});
test('nobody can post or act as someone else', async () => {
  no(await s.write(set('messages/m1', { uid: 'S', text: 'x' }), T.omar));
  yes(await s.write(set('messages/m1', { uid: 'O', text: 'x', at: { $op: 'now' } }), T.omar));
  no(await s.write(upd('messages/m1', { text: 'edited' }), T.omar)); no(await s.write(del('messages/m1'), T.sara)); yes(await s.write(del('messages/m1'), T.admin));
  no(await s.write(set('checkins/S_d', { uid: 'S', day: 'd' }), T.omar));
  no(await s.write(set('directory/S', { name: 'hacked' }, true), T.omar)); no(await s.write(set('directory/O', { role: 'admin' }, true), T.omar));
  yes(await s.write(set('directory/O', { name: 'Omar', role: 'member' }, true), T.omar)); yes(await s.write(set('directory/A', { role: 'admin' }, true), T.admin));
  no(await s.write(set('uidmap/' + P.admin, { uid: 'O' }), T.omar)); no(await s.write(set('uidmap/' + P.omar, { uid: 'A' }), T.omar));
  no(await s.write(set('config/app', { paused: true }), T.omar)); yes(await s.read({ path: 'config/app' }));
  for (const col of ['giftcodes', 'suggestions', 'reports', 'errors', 'fcmTokens', 'uidmap', 'members', 'anything']) no(await s.read({ col }, T.omar));
});
test('one refused write cancels the whole batch', async () => {
  no(await s.write([set('messages/ok', { uid: 'O', text: 'x' }), set('messages/bad', { uid: 'S', text: 'x' })], T.omar));
  assert.equal(s.get('messages/ok'), null);
});
test('malformed input is refused, not stored', async () => {
  const bad = (w) => s.write(w, T.admin).then((r) => no(r, 400));
  for (const path of ['config', 'config//x', 'a/b/c', 5]) await bad({ op: 'set', path, data: {} });
  no(await s.write(set('../x', {}), T.admin));
  await bad('{'); await bad({ op: 'drop', path: 'config/x' }); await bad(set('config/x', { $x: 1 })); await bad(set('config/x', { a: { $ts: 'soon' } })); await bad(set('config/x', [1]));
  assert.equal((await s.post('/api/write', '{"writes":[{"op":"set","path":"config/x","data":{"__proto__":{"admin":true}}}]}', T.admin)).status, 400);
  no(await s.read({ col: 'messages', where: [['a"\') OR 1=1 --', '==', 'x']] }, T.sara), 400);
  no(await s.read({ col: 'messages', order: ['at; DROP TABLE docs', 'desc'] }, T.sara), 400);
  assert.equal({}.admin, undefined); yes(await s.read({ col: 'messages' }, T.sara));
});
test('the website serves only website files', async () => {
  for (const p of ['/CLAUDE.md', '/AGENTS.md', '/server/server.js', '/firestore.rules', '/js/../CLAUDE.md', '/js/%2e%2e/CLAUDE.md', '/js/..%2f..%2fCLAUDE.md', '/.git/config', '/worker/aldewaniah-ai-worker.js', '/js'])
    assert.equal((await fetch(s.base + p)).status, 404, p);
  for (const p of ['/', '/js/app.js', '/css/styles.css', '/assets/icon-192.png', '/sw.js']) assert.equal((await fetch(s.base + p)).status, 200, p);
  assert.match(await (await fetch(s.base + '/js/firebase-config.js')).text(), /window\.BACKEND = location\.origin/);
  assert.match(await (await fetch(s.base + '/sw.js')).text(), /aldewaniah-home-v\d+/);
});
test('visitors can join a buzzer room and buzz, nothing else', async () => {
  const V = token('V'), room = 'buzzer/ABCD', buzz = (d) => set('buzzer/ABCD/buzzes/' + crypto.randomUUID(), { uid: 'V', name: 'ضيف', round: 1, at: { $op: 'now' }, ...d });
  const open = (host) => set(room, { hostUid: host, hostName: 'x', phase: 'idle', round: 0, players: { [host]: 'x' }, at: { $op: 'now' } });
  no(await s.write(open('V'), V)); no(await s.write(open('O'), T.sara)); no(await s.write(buzz(), V)); yes(await s.write(open('S'), T.sara));
  yes(await s.read({ path: room }, V)); no(await s.read({ col: 'buzzer' }, V)); no(await s.read({ path: room }));
  yes(await s.write(upd(room, { 'players.V': 'ضيف' }), V));
  for (const d of [{ 'players.S': 'مخترق' }, { 'players.S': { $op: 'delete' } }, { phase: 'armed' }, { hostUid: 'V' }, { 'players.V': 'x'.repeat(41) }, { 'players.V': { a: 1 } }]) no(await s.write(upd(room, d), V));
  yes(await s.write(buzz(), V)); yes(await s.read({ col: room + '/buzzes', order: ['at', 'asc'] }, V));
  for (const d of [{ uid: 'S' }, { extra: 'x' }, { name: 'x'.repeat(41) }]) no(await s.write(buzz(d), V));
  no(await s.write(del(room), V)); no(await s.write(del(room), T.omar)); no(await s.read({ col: 'messages' }, V));
  yes(await s.write(upd(room, { 'players.V': { $op: 'delete' } }), V)); yes(await s.write(del(room), T.sara));
});
