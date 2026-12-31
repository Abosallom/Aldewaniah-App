'use strict';
/* Runs on the home PC. It calls the cloud server over SSH (nothing at home is opened) and then
   1. lends it this PC's strong AI model, and
   2. brings home a copy of the data every hour.
   Settings: AldewaniahCopy/link.json  { "host": "...", "user": "pclink", "sshKey": "path", "copyKey": "..." }
   The copy is a complete data folder: the server can be started from it if the cloud one is ever lost. */
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { spawn } = require('node:child_process');
const { pipeline } = require('node:stream/promises');
const { DatabaseSync } = require('node:sqlite');
const { KEY } = require('./media');

const DAY = 86400000;

/** One full copy into `dir`. Throws, leaving the previous copy as it was, if anything is off. */
async function copyHome({ base, copyKey, dir, keepDays = 30, now = Date.now(), log = console.log }) {
  const get = async (p, minutes) => {
    const r = await fetch(base + p, { headers: { Authorization: 'Bearer ' + copyKey }, signal: AbortSignal.timeout(minutes * 60000) });
    if (!r.ok) throw new Error(p + ' answered ' + r.status);
    return r;
  };
  for (const d of ['backups', 'media/gallery', 'media/chat']) fs.mkdirSync(path.join(dir, d), { recursive: true });
  const { db, media } = await (await get('/api/copy', 5)).json();

  // The database: check it before it replaces the last good one.
  const part = path.join(dir, 'incoming.db'), main = path.join(dir, 'aldewaniah.db');
  await pipeline((await get('/api/copy/file?name=db', 30)).body, fs.createWriteStream(part));
  const got = crypto.createHash('sha256').update(fs.readFileSync(part)).digest('hex');
  if (got !== db.sha256) throw new Error('the database arrived damaged');
  const test = new DatabaseSync(part, { readOnly: true });
  const state = test.prepare('PRAGMA integrity_check').get().integrity_check; test.close();
  if (state !== 'ok') throw new Error('the database is damaged: ' + state);
  fs.copyFileSync(part, path.join(dir, 'backups', new Date(now).toISOString().slice(0, 10) + '.db'));
  for (const f of ['-wal', '-shm']) fs.rmSync(main + f, { force: true });
  fs.renameSync(part, main);
  const days = fs.readdirSync(path.join(dir, 'backups')).filter((f) => /^\d{4}-\d\d-\d\d\.db$/.test(f)).sort();
  days.slice(0, -keepDays).forEach((f) => fs.rmSync(path.join(dir, 'backups', f)));

  // Photos and videos: only what is new.
  const at = (key) => path.join(dir, 'media', ...key.split('/')), failed = []; let copied = 0;
  for (const m of media) {
    if (!KEY.test(m.key) || (fs.existsSync(at(m.key)) && fs.statSync(at(m.key)).size === m.size)) continue;
    try {
      await pipeline((await get('/api/copy/file?name=' + encodeURIComponent(m.key), 30)).body, fs.createWriteStream(at(m.key) + '.part'));
      if (fs.statSync(at(m.key) + '.part').size !== m.size) throw new Error('incomplete');
      fs.renameSync(at(m.key) + '.part', at(m.key)); copied++;
    } catch (e) { fs.rmSync(at(m.key) + '.part', { force: true }); failed.push(m.key); }
  }

  // What members deleted leaves the copy too, but only after 30 days, in case it was a mistake.
  const listFile = path.join(dir, 'deleted.json'), live = new Set(media.map((m) => m.key));
  const before = fs.existsSync(listFile) ? JSON.parse(fs.readFileSync(listFile, 'utf8')) : {}, gone = {};
  for (const d of ['gallery', 'chat']) for (const f of fs.readdirSync(path.join(dir, 'media', d))) {
    const key = d + '/' + f;
    if (live.has(key) || f.endsWith('.part')) continue;
    if (now - (before[key] || now) > keepDays * DAY) fs.rmSync(at(key)); else gone[key] = before[key] || now;
  }
  fs.writeFileSync(listFile, JSON.stringify(gone));
  const result = { at: new Date(now).toISOString(), copied, failed: failed.length, total: media.length };
  fs.writeFileSync(path.join(dir, 'last-copy.json'), JSON.stringify(result));
  log(result.at, 'copy saved:', copied, 'new files,', failed.length, 'failed,', media.length, 'in total');
  return result;
}

/** Keeps the SSH link open, starting it again whenever it drops. */
function keepLink({ host, user = 'pclink', sshKey, port = 22, ai = 11434, local = 8790, log = console.log, wait = 15000 }) {
  let child, stopped = false;
  const open = () => {
    child = spawn('ssh', ['-N', '-T', '-i', sshKey, '-p', String(port), '-o', 'BatchMode=yes', '-o', 'IdentitiesOnly=yes', '-o', 'ExitOnForwardFailure=yes',
      '-o', 'ServerAliveInterval=20', '-o', 'ServerAliveCountMax=3', '-o', 'StrictHostKeyChecking=accept-new',
      '-R', `127.0.0.1:11435:127.0.0.1:${ai}`, '-L', `127.0.0.1:${local}:127.0.0.1:8787`, `${user}@${host}`], { stdio: ['ignore', 'ignore', 'inherit'] });
    child.on('error', (e) => log('link:', e.message));
    child.on('close', () => { if (!stopped) { log('link closed, trying again'); setTimeout(() => { if (!stopped) open(); }, wait); } });
  };
  open();
  return () => { stopped = true; child.kill(); };
}
module.exports = { copyHome, keepLink };

if (require.main === module) {
  const dir = process.env.ALDEWANIAH_COPY || path.join(os.homedir(), 'AldewaniahCopy');
  const cfg = JSON.parse(fs.readFileSync(path.join(dir, 'link.json'), 'utf8'));
  const stop = keepLink(cfg);
  const run = () => copyHome({ base: `http://127.0.0.1:${cfg.local || 8790}`, copyKey: cfg.copyKey, dir }).then(() => 3600000, (e) => { console.log(new Date().toISOString(), 'copy failed:', e.message); return 300000; })
    .then((next) => setTimeout(run, next));
  setTimeout(run, 8000);
  for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => { stop(); process.exit(0); });
}
