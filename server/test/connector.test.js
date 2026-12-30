'use strict';
/* Runs the real js/backend.js for two members against a real server. */
const { test, before, after } = require('node:test'), assert = require('node:assert'), fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const { boot, T, P } = require('./helpers');
let s; before(async () => { s = await boot(); }); after(() => s.stop());
const until = async (fn, what) => { for (let i = 0; i < 300; i++) { if (fn()) return; await new Promise((r) => setTimeout(r, 10)); } assert.fail('timed out: ' + what); };
function phone(uid, tok) {
  let user = uid ? { uid, getIdToken: async () => tok } : null; const cbs = [];
  const auth = { get currentUser() { return user; }, onAuthStateChanged: (f) => { cbs.push(f); setTimeout(() => f(user), 0); } };
  const w = { BACKEND: s.base, firebase: { auth: () => auth }, fetch, AbortController, TextDecoder, setTimeout, console, crypto: globalThis.crypto, addEventListener() {}, document: { addEventListener() {} } };
  w.window = w; vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../../js/backend.js'), 'utf8'), w);
  return { fb: w.firebase, db: w.firebase.firestore(), FV: w.firebase.firestore.FieldValue, login: (u, t) => { user = u && { uid: u, getIdToken: async () => t }; cbs.forEach((f) => f(user)); } };
}
test('a message sent on one phone appears live on the other', async () => {
  const a = phone('S', T.sara), b = phone('O', T.omar), seen = []; let snap;
  b.db.collection('messages').orderBy('at', 'desc').limit(150).onSnapshot((x) => { snap = x; x.docChanges().forEach((c) => seen.push(c.type + ':' + c.doc.data().text)); });
  await until(() => snap, 'first snapshot'); assert.equal(snap.empty, true);
  const ref = await a.db.collection('messages').add({ text: 'السلام', uid: 'S', skip: undefined, at: a.FV.serverTimestamp() });
  await a.db.collection('messages').add({ text: 'ثاني', uid: 'S', at: a.FV.serverTimestamp() });
  await until(() => snap.size === 2, 'two messages');
  assert.deepEqual(snap.docs.map((d) => d.data().text), ['ثاني', 'السلام']); const at = snap.docs[1].data().at;
  assert.ok(Math.abs(at.toMillis() - Date.now()) < 5000 && at.toDate().getTime() === at.toMillis() && at.seconds > 1e9);
  await phone('A', T.admin).db.collection('messages').doc(ref.id).delete();
  await until(() => snap.size === 1, 'delete'); assert.deepEqual(seen, ['added:السلام', 'added:ثاني', 'removed:السلام']);
});
test('merge, nested update, counters, lists and field delete behave like Firestore', async () => {
  const { db, FV, fb } = phone('A', T.admin), r = db.collection('config').doc('t');
  await r.set({ a: { x: 1, y: 2 }, list: ['a'], n: 1, gone: 1, when: fb.firestore.Timestamp.fromDate(new Date(5250)) });
  await r.set({ a: { x: 9 }, n: FV.increment(4), list: FV.arrayUnion('a', 'b'), gone: FV.delete() }, { merge: true });
  await r.update({ 'a.z.q': 3, list: FV.arrayRemove('a') });
  const d = await r.get(), v = JSON.parse(JSON.stringify(d.data())); assert.deepEqual(v, { a: { x: 9, y: 2, z: { q: 3 } }, list: ['b'], n: 5, when: { seconds: 5, nanoseconds: 250000000 } });
  assert.equal(d.data().when.toMillis(), 5250); await r.update({ a: { only: 1 } }); assert.equal((await r.get()).get('a.only'), 1); assert.equal((await r.get()).get('a.x'), undefined);
  await assert.rejects(db.collection('config').doc('nope').update({ a: 1 }), (e) => e.code === 'not-found');
  const b = db.batch(); b.set(db.collection('config').doc('b1'), { v: 1 }); b.delete(r); await b.commit(); assert.equal((await r.get()).exists, false); assert.equal((await db.collection('config').doc('b1').get()).exists, true);
});
test('two people paying the same split at the same time both count', async () => {
  s.set('splits/x', { byUid: 'A', paid: [] });
  const pay = ({ db }, uid) => db.runTransaction(async (tx) => { const ref = db.collection('splits').doc('x'), d = (await tx.get(ref)).data(); await new Promise((r) => setTimeout(r, 20)); tx.update(ref, { paid: d.paid.concat(uid) }); });
  await Promise.all([pay(phone('S', T.sara), 'S'), pay(phone('O', T.omar), 'O'), pay(phone('A', T.admin), 'A')]); assert.deepEqual([...s.get('splits/x').paid].sort(), ['A', 'O', 'S']);
});
test('login, logout and removal change what a phone sees immediately', async () => {
  const p = phone(null), cfg = [], errs = []; let msgs = 0;
  p.db.collection('config').doc('app').onSnapshot((d) => cfg.push(d.exists)); await until(() => cfg.length, 'pause screen before login');
  p.db.collection('messages').onSnapshot(() => {}, (e) => errs.push(e.code)); await until(() => errs.length, 'guest refused'); assert.deepEqual(errs, ['permission-denied']);
  s.set('members/' + P.new, { status: 'approved', name: 'N' }); p.login('N', T.new); await new Promise((r) => setTimeout(r, 50));
  p.db.collection('messages').onSnapshot(() => msgs++, (e) => errs.push('removed:' + e.code)); await until(() => msgs, 'member sees chat');
  s.app.store.commit([{ op: 'delete', path: 'members/' + P.new }]); await until(() => errs.length === 2, 'cut off'); assert.equal(errs[1], 'removed:permission-denied');
  await assert.rejects(p.db.collection('messages').get(), (e) => e.code === 'permission-denied');
});
test('phones reconnect by themselves and catch up', async () => {
  const p = phone('S', T.sara); let n = -1; p.db.collection('events').orderBy('date').onSnapshot((x) => { n = x.size; }); await until(() => n === 0, 'connected');
  s.app.server.closeAllConnections(); s.set('events/1', { byUid: 'A', date: '2027-01-01' }); await until(() => n === 1, 'caught up');
});
