/* ===========================================================
   Buzzer (البازر) — quiz buzzer, shared by the website and the
   iPhone app (BuzzerView.swift): anyone can play with anyone.

   buzzer/{code} = { hostUid, hostName, phase:'idle'|'armed', round, players:{uid:name}, at }
   buzzer/{code}/buzzes/{id} = { uid, name, round, at }

   - Host (مقدّم): a member. Creates the room, arms/stops rounds,
     removes players, and also plays.
   - Player: joins by code + name. Visitors without an account can
     join too (anonymous login), but can't open rooms.

   Order = the server's receive time (one clock for everybody).
   =========================================================== */
(function () {
  const CODE_CHARS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  const code4 = () => Array.from({ length: 4 }, () => CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)]).join('');

  let session = null; // open room (so we can leave it on re-render)

  async function ensureAuth() {
    if (!firebase.apps.length) firebase.initializeApp(window.FIREBASE_CONFIG);
    const auth = firebase.auth();
    return auth.currentUser || (await auth.signInAnonymously()).user;
  }
  const isMember = () => !!(window.Auth && Auth.isMember && Auth.isMember());
  function defaultName() {
    try { const m = isMember() && Auth.member(); return (m && m.name) || ''; } catch (e) { return ''; }
  }

  Sections.add({
    id: 'buzzer',
    title: { ar: 'البازر', en: 'Buzzer' },
    subtitle: { ar: 'تنافسوا بالضغط — كل واحد من جواله', en: 'Race to buzz — each on their own phone' },
    icon: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7"><circle cx="12" cy="13" r="7"/><path d="M12 3v3M9 4h6M5.5 8L4 6.5M18.5 8L20 6.5"/></svg>',
    strings: {
      ar: {
        bz_title: 'البازر', bz_sub: 'لعبة الضغط — كل لاعب من جواله، والضيوف ينضمون بالرمز',
        bz_name: 'اسمك', bz_name_ph: 'اكتب اسمك للانضمام',
        bz_create: 'أنشئ غرفة (مقدّم)', bz_join: 'انضم بغرفة', bz_code: 'رمز الغرفة',
        bz_join_btn: 'انضمام', bz_need_name: 'اكتب اسمك أولاً', bz_room: 'الغرفة',
        bz_host: 'المقدّم', bz_players: 'اللاعبون', bz_arm: 'ابدأ الجولة', bz_reset: 'إيقاف/تصفير',
        bz_round: 'الجولة', bz_results: 'الترتيب', bz_waiting: 'بانتظار بدء الجولة…',
        bz_press: 'اضغـط!', bz_armed: 'استعد… اضغط بسرعة!', bz_you: 'أنت',
        bz_first: 'الأول!', bz_buzzed: 'سجّلت ضغطتك', bz_leave: 'مغادرة',
        bz_connecting: 'جارٍ الاتصال…', bz_failed: 'تعذّر الاتصال، حاول مرة ثانية',
        bz_no_room: 'لا توجد غرفة بهذا الرمز', bz_over: 'انتهت الغرفة', bz_members: 'إنشاء الغرف للأعضاء، وتقدر تنضم برمز',
        bz_share: 'شارك الرمز مع اللاعبين', bz_kick: 'إزالة', bz_ms: 'مللي ثانية'
      },
      en: {
        bz_title: 'Buzzer', bz_sub: 'Tap-to-buzz — everyone on their own phone, guests join by code',
        bz_name: 'Your name', bz_name_ph: 'Type your name to join',
        bz_create: 'Create room (host)', bz_join: 'Join a room', bz_code: 'Room code',
        bz_join_btn: 'Join', bz_need_name: 'Enter your name first', bz_room: 'Room',
        bz_host: 'Host', bz_players: 'Players', bz_arm: 'Start round', bz_reset: 'Stop / reset',
        bz_round: 'Round', bz_results: 'Order', bz_waiting: 'Waiting for the round to start…',
        bz_press: 'BUZZ!', bz_armed: 'Get ready… buzz fast!', bz_you: 'You',
        bz_first: 'First!', bz_buzzed: 'Your buzz is in', bz_leave: 'Leave',
        bz_connecting: 'Connecting…', bz_failed: 'Couldn’t connect, please try again',
        bz_no_room: 'No room with that code', bz_over: 'The room has ended', bz_members: 'Members open rooms; you can join with a code',
        bz_share: 'Share the code with players', bz_kick: 'Remove', bz_ms: 'ms'
      }
    },

    render(view) {
      // tear down any previous session when re-entering
      if (session) { try { session.close(); } catch (e) {} session = null; }

      view.appendChild(UI.pageTitle(I18n.t('bz_title'), I18n.t('bz_sub')));
      const root = UI.el('div', { class: 'bz' });
      view.appendChild(root);
      lobby();

      function lobby() {
        if (session) { try { session.close(); } catch (e) {} session = null; }
        root.innerHTML = '';
        const name = UI.el('input', { class: 'fld', value: defaultName(), placeholder: I18n.t('bz_name_ph') });
        const codeIn = UI.el('input', { class: 'fld', maxlength: '4', placeholder: 'ABCD',
          style: 'text-transform:uppercase;letter-spacing:4px;text-align:center;font-weight:700' });
        const err = UI.el('p', { class: 'auth-err' });

        root.appendChild(UI.el('div', { class: 'card' }, [
          UI.el('div', { class: 'field' }, [UI.el('label', null, I18n.t('bz_name')), name]),
          UI.el('button', { class: 'btn btn-green btn-block', style: 'margin-top:4px',
            onclick: () => { if (!name.value.trim()) { err.textContent = I18n.t('bz_need_name'); return; } startHost(name.value.trim()); } },
            I18n.t('bz_create')),
          err
        ]));

        root.appendChild(UI.el('div', { class: 'card' }, [
          UI.el('h3', { class: 'card-title' }, I18n.t('bz_join')),
          UI.el('div', { class: 'field' }, [UI.el('label', null, I18n.t('bz_code')), codeIn]),
          UI.el('button', { class: 'btn btn-block',
            onclick: () => {
              const c = (codeIn.value || '').toUpperCase().trim();
              if (!name.value.trim()) { err.textContent = I18n.t('bz_need_name'); return; }
              if (c.length !== 4) { err.textContent = I18n.t('bz_code'); return; }
              startPlayer(c, name.value.trim());
            } }, I18n.t('bz_join_btn'))
        ]));
      }

      /* ----------------------- ROOM ----------------------- */
      const say = (key) => { root.innerHTML = ''; root.appendChild(UI.el('p', { class: 'muted', style: 'text-align:center' }, I18n.t(key))); };
      function stop(key) { lobby(); root.querySelector('.auth-err').textContent = I18n.t(key); }

      async function startHost(name) {
        say('bz_connecting');
        try {
          const me = await ensureAuth(), code = code4();
          await firebase.firestore().collection('buzzer').doc(code).set({ hostUid: me.uid, hostName: name, phase: 'idle', round: 0,
            players: { [me.uid]: name }, at: firebase.firestore.FieldValue.serverTimestamp() });
          play(code, me.uid, name);
        } catch (e) { stop(isMember() ? 'bz_failed' : 'bz_members'); }
      }

      async function startPlayer(code, name) {
        say('bz_connecting');
        try {
          const me = await ensureAuth(), ref = firebase.firestore().collection('buzzer').doc(code);
          if (!(await ref.get()).exists) return stop('bz_no_room');
          await ref.update({ ['players.' + me.uid]: name });
          play(code, me.uid, name);
        } catch (e) { stop('bz_failed'); }
      }

      function play(code, me, myName) {
        const FV = firebase.firestore.FieldValue;
        const ref = firebase.firestore().collection('buzzer').doc(code), buzzes = ref.collection('buzzes');
        let room = null, all = [];
        const isHost = () => !!room && room.hostUid === me;
        const order = () => all.filter((b) => room && b.round === room.round);

        const offRoom = ref.onSnapshot((d) => {
          const now = d.data();
          if (!now || !(now.players || {})[me]) {            // room closed, or the host removed me
            if (room && !d.metadata.fromCache) { session.close(true); session = null; stop('bz_over'); }
            return;
          }
          room = now; paint();
        }, () => stop('bz_failed'));
        const offBuzzes = buzzes.orderBy('at').onSnapshot((q) => {
          all = q.docs.map((d) => { const b = d.data(); return { uid: b.uid, name: b.name, round: b.round, ms: b.at ? b.at.toMillis() : Date.now() }; });
          paint();
        }, () => {});

        session = {
          close(gone) {
            offRoom(); offBuzzes();
            if (gone) return;
            if (isHost()) ref.delete().catch(() => {});
            else ref.update({ ['players.' + me]: FV.delete() }).catch(() => {});
          }
        };

        async function arm() {
          const old = await buzzes.get();
          old.docs.forEach((d) => d.ref.delete().catch(() => {}));
          ref.update({ phase: 'armed', round: room.round + 1 });
        }
        function buzz() {
          if (room.phase !== 'armed' || order().some((b) => b.uid === me)) return;
          buzzes.add({ uid: me, name: myName, round: room.round, at: FV.serverTimestamp() }).catch(() => {});
        }

        function paint() {
          if (!room) return;
          root.innerHTML = '';
          root.appendChild(UI.el('div', { class: 'bz-codecard' }, [
            UI.el('div', { class: 'bz-code-label' }, I18n.t(isHost() ? 'bz_share' : 'bz_code')),
            UI.el('div', { class: 'bz-code' }, code),
            UI.el('div', { class: 'bz-round' }, I18n.t('bz_round') + ' ' + room.round)
          ]));
          if (isHost()) root.appendChild(UI.el('div', { class: 'bz-hostctrl' }, [
            UI.el('button', { class: 'btn btn-green', onclick: arm }, I18n.t('bz_arm')),
            UI.el('button', { class: 'btn btn-ghost', onclick: () => ref.update({ phase: 'idle' }) }, I18n.t('bz_reset'))
          ]));

          const list = order(), mine = list.findIndex((b) => b.uid === me) + 1, live = room.phase === 'armed' && !mine;
          root.appendChild(UI.el('div', { class: 'bz-buzz-wrap' }, [UI.el('button', {
            class: 'bz-buzz big' + (live ? ' live' : '') + (mine ? ' done' : ''), disabled: live ? null : 'true', onclick: buzz
          }, mine === 1 ? I18n.t('bz_first') : mine ? '#' + mine : I18n.t(live ? 'bz_press' : 'bz_waiting'))]));
          root.appendChild(results(list, me));

          const roster = UI.el('div', { class: 'bz-roster' }, [UI.el('div', { class: 'bz-roster-h' }, I18n.t('bz_players'))]);
          Object.keys(room.players).sort((a, b) => room.players[a].localeCompare(room.players[b])).forEach((uid) => {
            roster.appendChild(UI.el('div', { class: 'bz-rosrow' }, [
              UI.el('span', null, room.players[uid] + (uid === room.hostUid ? ' (' + I18n.t('bz_host') + ')' : '')),
              isHost() && uid !== me ? UI.el('button', { class: 'bz-kick', title: I18n.t('bz_kick'), onclick: () => ref.update({ ['players.' + uid]: FV.delete() }) }, '×') : null
            ]));
          });
          root.appendChild(roster);
          root.appendChild(UI.el('button', { class: 'bz-leave', onclick: lobby }, I18n.t('bz_leave')));
        }
      }

      /* ----------------------- shared ----------------------- */
      function results(order, me) {
        const box = UI.el('div', { class: 'bz-results' });
        box.appendChild(UI.el('div', { class: 'bz-results-h' }, I18n.t('bz_results')));
        if (!order || !order.length) { box.appendChild(UI.el('div', { class: 'bz-empty' }, '—')); return box; }
        order.forEach((o, i) => {
          box.appendChild(UI.el('div', { class: 'bz-resrow' + (i === 0 ? ' first' : '') + (o.uid === me ? ' me' : '') }, [
            UI.el('span', { class: 'bz-rank' }, String(i + 1)),
            UI.el('span', { class: 'bz-rname' }, o.name),
            UI.el('span', { class: 'bz-rms' }, (i === 0 ? '' : '+') + (i === 0 ? '0' : (o.ms - order[0].ms)) + ' ' + I18n.t('bz_ms'))
          ]));
        });
        return box;
      }
    }
  });
})();
