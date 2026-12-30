'use strict';
/* Notifications. The server sees every new message itself, so apps no longer ask
   for a push — nobody can fake one. Delivery goes through Firebase Messaging
   (Apple and Google only accept pushes from their own networks).
   Needs <data>/service-account.json; without it, push is simply off. */
const fs = require('node:fs');
const crypto = require('node:crypto');

module.exports = function makePush({ store, keyFile, site, fetch = globalThis.fetch, log = console.log }) {
  let sa = null, cached = null, exp = 0;
  try { sa = JSON.parse(fs.readFileSync(keyFile, 'utf8')); } catch (e) { log('push: off (no service-account.json)'); }

  async function accessToken() {
    const now = Math.floor(Date.now() / 1000);
    if (cached && now < exp - 120) return cached;
    const b = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
    const body = b({ alg: 'RS256', typ: 'JWT' }) + '.' + b({ iss: sa.client_email, iat: now, exp: now + 3600,
      aud: 'https://oauth2.googleapis.com/token', scope: 'https://www.googleapis.com/auth/firebase.messaging' });
    const jwt = body + '.' + crypto.sign('RSA-SHA256', Buffer.from(body), sa.private_key).toString('base64url');
    const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=' + jwt });
    if (!r.ok) throw new Error('google sign-in failed ' + r.status);
    const j = await r.json();
    cached = j.access_token; exp = now + (j.expires_in || 3600);
    return cached;
  }

  async function sendTo(uids, { title, body, kind, hash }) {
    if (!sa || !uids.length) return 0;
    const jobs = [];
    for (const uid of uids) for (const token of (store.get('fcmTokens/' + uid) || {}).tokens || []) jobs.push([uid, token]);
    if (!jobs.length) return 0;
    const auth = 'Bearer ' + await accessToken(), tag = kind + '-msg';
    const done = await Promise.all(jobs.map(async ([uid, token]) => {
      try {
        const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, { method: 'POST',
          headers: { Authorization: auth, 'Content-Type': 'application/json' },
          body: JSON.stringify({ message: { token, data: { kind },
            notification: { title: title.slice(0, 60), body: body.slice(0, 140) },
            apns: { payload: { aps: { sound: 'default', 'thread-id': tag } } },
            webpush: { headers: { TTL: '3600' }, fcm_options: { link: site + '/#' + hash },
              notification: { tag, icon: site + '/assets/icon-192.png', badge: site + '/assets/favicon-32.png', dir: 'rtl', lang: 'ar' } } } }) });
        if (r.status === 404 && store.get('fcmTokens/' + uid)) // phone uninstalled the app
          store.commit([{ op: 'update', path: 'fcmTokens/' + uid, data: { tokens: { $op: 'remove', v: [token] } } }]);
        return r.ok;
      } catch (e) { return false; }
    }));
    return done.filter(Boolean).length;
  }

  const nameOf = (d) => (store.get('directory/' + d.uid) || {}).name || d.name || '';
  const preview = (d) => d.text || (d.imageKey ? '📷 صورة' : d.audioKey ? '🎤 رسالة صوتية' : d.videoKey ? '🎥 فيديو' : '…');
  const isMember = (uid) => store.query({ col: 'uidmap', where: [['uid', '==', uid]] })
    .some((r) => { const m = store.get('members/' + r.id); return m && (m.status === 'approved' || m.approved === true); });

  function onEvents(events) {
    for (const { path, col, before, after } of events) {
      if (before || !after) continue;                       // new documents only
      let job = null;
      if (col === 'messages') {
        const uids = store.query({ col: 'fcmTokens' }).map((r) => r.id).filter((u) => u !== after.uid && isMember(u));
        job = [uids, { title: 'الديوانية — الدردشة', body: nameOf(after) + ': ' + preview(after), kind: 'chat', hash: 'chat' }];
      } else if (/^dms\/[^/]+\/msgs$/.test(col)) {
        const t = store.get('dms/' + path.split('/')[1]) || { members: [] };
        job = [t.members.filter((u) => u !== after.uid && isMember(u)),
          { title: '✉️ رسالة خاصة — ' + nameOf(after), body: preview(after), kind: 'dm', hash: 'chat/priv' }];
      } else if (col === 'members' && after.status === 'pending') {
        const admins = store.query({ col: 'members', where: [['admin', '==', true]] })
          .map((r) => (store.get('uidmap/' + r.id) || {}).uid).filter(Boolean);
        job = [admins, { title: 'طلب انضمام جديد', body: String(after.name || ''), kind: 'join', hash: 'admin' }];
      }
      if (job) sendTo(...job).catch((e) => log('push failed:', e.message));
    }
  }
  return { onEvents, sendTo, on: !!sa };
};
