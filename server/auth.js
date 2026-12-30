'use strict';
/* Checks Firebase login tokens on this machine. Firebase is used ONLY to send the
   SMS code / check the password; everything after that is decided here. */
const crypto = require('node:crypto');
const CERTS = 'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';

module.exports = function makeAuth({ project, certs: fixed, fetch = globalThis.fetch }) {
  let certs = fixed || {}, goodUntil = fixed ? Infinity : 0, lastTry = 0;
  const seen = new Map();   // token -> user, so the signature is checked once

  async function key(kid) {
    const now = Date.now();
    if ((now > goodUntil || !certs[kid]) && !fixed && now - lastTry > 30000) {
      lastTry = now;
      try {
        const r = await fetch(CERTS);
        if (r.ok) {
          certs = await r.json();
          goodUntil = now + 1000 * Number((/max-age=(\d+)/.exec(r.headers.get('cache-control') || '') || [0, 3600])[1]);
          lastTry = 0;
        }
      } catch (e) { /* offline: keep using the keys we have */ }
    }
    return Object.hasOwn(certs, kid) ? crypto.createPublicKey(certs[kid]) : null;
  }

  /** @returns {uid, phone, exp} or null if the token isn't genuine and current. */
  async function verify(token) {
    if (!token) return null;
    const now = Date.now() / 1000;
    const hit = seen.get(token);
    if (hit) { if (hit.exp > now) return hit; seen.delete(token); return null; }
    try {
      const [h, p, s] = token.split('.');
      const head = JSON.parse(Buffer.from(h, 'base64url')), c = JSON.parse(Buffer.from(p, 'base64url'));
      if (head.alg !== 'RS256') return null;
      const k = await key(String(head.kid));
      if (!k || !crypto.verify('RSA-SHA256', Buffer.from(h + '.' + p), k, Buffer.from(s, 'base64url'))) return null;
      if (c.aud !== project || c.iss !== 'https://securetoken.google.com/' + project) return null;
      if (!c.sub || !(c.exp > now) || !(c.iat < now + 300)) return null;
      const user = { uid: c.sub, phone: c.phone_number || null, exp: c.exp };
      if (seen.size > 500) seen.clear();
      seen.set(token, user);
      return user;
    } catch (e) { return null; }
  }
  return { verify };
};
