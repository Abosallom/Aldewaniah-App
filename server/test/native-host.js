'use strict';
/* A throwaway server with made-up members, for testing the iPhone app in the simulator.
   node server/test/native-host.js [port]  → prints one login token per member. See server/README.md. */
const { boot, T } = require('./helpers');
boot({ port: Number(process.argv[2]) || 8790 }).then(({ app, base, set, stop }) => {
  // A message saying DROP cuts every connection, like a phone losing its signal.
  app.store.listeners.push((ev) => { if (ev.some((e) => e.after && e.after.text === 'DROP')) setTimeout(() => app.server.closeAllConnections(), 100); });
  const now = Date.now(), day = (() => { const d = new Date(now - 6 * 3600e3); return [d.getFullYear(), d.getMonth() + 1, d.getDate()].join('-'); })();
  for (const [uid, name] of [['A', 'عبدالله'], ['S', 'سارة'], ['O', 'عمر']]) set('directory/' + uid, { name });
  set('checkins/O_' + day, { uid: 'O', name: 'عمر', day, at: { $ts: now - 36e5 } });
  set('messages/m1', { text: 'مساء الخير يا جماعة', name: 'عمر', uid: 'O', at: { $ts: now - 5e6 } });
  set('messages/m2', { text: 'العشاء عندي الليلة 🍽️', name: 'سارة', uid: 'S', at: { $ts: now - 4e6 } });
  set('polls/p1', { q: 'وين نتعشّى؟', options: ['الديوانية', 'المزرعة'], votes: { O: 0, S: 1 }, closed: false, byUid: 'O', byName: 'عمر', at: { $ts: now - 3e6 } });
  set('splits/s1', { title: 'عشاء الخميس', total: 300, byUid: 'O', byName: 'عمر', at: { $ts: now - 2e6 },
    parts: [{ uid: 'A', name: 'عبدالله', amount: 100, paid: false }, { uid: 'S', name: 'سارة', amount: 100, paid: true }, { uid: 'O', name: 'عمر', amount: 100, paid: true }] });
  console.log(JSON.stringify({ base, tokens: T }));
  for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => stop().then(() => process.exit(0)));
});
