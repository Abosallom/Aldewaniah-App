/* ===========================================================
   AI Assistant (مساعد الديوانية) — a members-only support chat.
   A floating button on every screen opens a panel that talks to
   the Cloudflare Workers AI worker. Members can also send an
   app-improvement suggestion straight to the admin.
   =========================================================== */
(function () {
  const AI_WORKER = window.BACKEND || 'https://aldewaniah-ai.mulhaqdb.workers.dev';

  I18n.extend({
    ar: {
      ai_title: 'مساعد الديوانية', ai_sub: 'اسألني عن التطبيق أو أي شيء',
      ai_ph: 'اكتب سؤالك…', ai_send: 'إرسال', ai_hi: 'حياك الله! كيف أقدر أساعدك؟',
      ai_err: 'تعذّر الوصول للمساعد، حاول لاحقًا', ai_thinking: 'يكتب…',
      ai_suggest: '💡 اقتراح للمشرف', ai_suggest_ph: 'اكتب اقتراحك لتحسين التطبيق…',
      ai_suggest_sent: 'تم إرسال اقتراحك للمشرف، شكرًا لك ✅', ai_suggest_send: 'إرسال الاقتراح',
      ai_cancel: 'إلغاء'
    },
    en: {
      ai_title: 'Dewaniah Assistant', ai_sub: 'Ask me about the app or anything',
      ai_ph: 'Type your question…', ai_send: 'Send', ai_hi: 'Hi! How can I help you?',
      ai_err: "Couldn't reach the assistant, try later", ai_thinking: 'typing…',
      ai_suggest: '💡 Suggest to admin', ai_suggest_ph: 'Write your improvement idea…',
      ai_suggest_sent: 'Your suggestion was sent to the admin, thank you ✅', ai_suggest_send: 'Send suggestion',
      ai_cancel: 'Cancel'
    }
  });

  /* ── THE ASSISTANT MARK ────────────────────────────────────────────────
     A pointed Dewaniah arch drawn as a speech bubble, with an AI spark
     inside it. The button used to show `assets/icon-192.png` — the app's
     own icon — so it read as "the app", not as "ask me something". The
     tail sits bottom-LEFT because the app is Arabic-first and the button
     is pinned left.

     Inline SVG rather than a PNG: it stays sharp at 56px on the button and
     at 34px in the panel header, it costs no extra request, and it takes
     its colour from `currentColor` so the whitelabel build can repaint it
     by setting one CSS property instead of shipping a second file. */
  const MARK =
    '<svg class="ai-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">' +
      '<path class="ai-mark-arch" d="M12 2.8C8.3 3.8 5.2 6.9 5.2 10.9V14.6c0 1.4.9 2.3 2.3 2.3h2.4' +
        'l-1 3.9 4.5-3.9h3.1c1.4 0 2.3-.9 2.3-2.3v-3.7c0-4-3.1-7.1-6.8-8.1z"/>' +
      '<path class="ai-mark-spark" d="M12 6.2c.45 2.65 1.25 3.45 3.9 3.9-2.65.45-3.45 1.25-3.9 3.9' +
        '-.45-2.65-1.25-3.45-3.9-3.9 2.65-.45 3.45-1.25 3.9-3.9z"/>' +
    '</svg>';

  let fab = null, history = [];

  function isMember() { return !!(window.Auth && Auth.isMember && Auth.isMember()); }

  function ensureFab() {
    if (!fab) {
      fab = UI.el('button', { class: 'ai-fab', 'aria-label': I18n.t('ai_title'), title: 'مساعد الديوانية', onclick: openPanel,
        html: MARK });
      document.body.appendChild(fab);
    }
    // Hide on the Chat tab (group AND private sub-routes like #chat/priv/...)
    // so it never overlaps the chat/DM send button.
    const onChat = (location.hash || '').replace('#', '').split('?')[0].split('/')[0] === 'chat';
    fab.style.display = (isMember() && !onChat) ? 'flex' : 'none';
  }

  function openPanel() {
    const backdrop = UI.el('div', { class: 'ai-backdrop' });
    const close = () => backdrop.remove();
    backdrop.onclick = (e) => { if (e.target === backdrop) close(); };

    const msgs = UI.el('div', { class: 'ai-msgs' });
    const input = UI.el('input', { class: 'ai-input', type: 'text', placeholder: I18n.t('ai_ph'), maxlength: '500' });
    const sendBtn = UI.el('button', { class: 'btn btn-green ai-send', onclick: send }, I18n.t('ai_send'));
    input.addEventListener('keydown', (e) => { if (e.key === 'Enter') send(); });

    const header = UI.el('div', { class: 'ai-head' }, [
      // The mark rides beside the name so the panel and the button are
      // recognisably the same thing once the panel covers the button.
      UI.el('div', { class: 'ai-h-id' }, [
        UI.el('span', { class: 'ai-h-mark', html: MARK }),
        UI.el('div', null, [
          UI.el('div', { class: 'ai-h-title' }, I18n.t('ai_title')),
          UI.el('div', { class: 'ai-h-sub' }, I18n.t('ai_sub'))
        ])
      ]),
      UI.el('button', { class: 'ai-close', onclick: close, 'aria-label': 'close' }, '×')
    ]);
    const suggestBtn = UI.el('button', { class: 'ai-suggest', onclick: () => openSuggest() }, I18n.t('ai_suggest'));
    const panel = UI.el('div', { class: 'ai-panel' }, [
      header, msgs, suggestBtn,
      UI.el('div', { class: 'ai-bar' }, [input, sendBtn])
    ]);
    backdrop.appendChild(panel);
    document.body.appendChild(backdrop);

    // greet + replay any history
    if (!history.length) addBubble(msgs, 'bot', I18n.t('ai_hi'));
    else history.forEach((m) => addBubble(msgs, m.role === 'user' ? 'user' : 'bot', m.content));
    setTimeout(() => input.focus(), 60);

    function addBubble(container, who, text) {
      const b = UI.el('div', { class: 'ai-row ' + who }, [UI.el('div', { class: 'ai-msg' }, text)]);
      container.appendChild(b); container.scrollTop = container.scrollHeight;
      return b;
    }

    async function send() {
      const text = (input.value || '').trim();
      if (!text) return;
      input.value = '';
      addBubble(msgs, 'user', text);
      history.push({ role: 'user', content: text });
      const typing = addBubble(msgs, 'bot typing', I18n.t('ai_thinking'));
      sendBtn.disabled = true;
      try {
        const tk = await firebase.auth().currentUser.getIdToken();
        const res = await fetch(AI_WORKER + '/chat', {
          method: 'POST', headers: { Authorization: 'Bearer ' + tk, 'Content-Type': 'application/json' },
          body: JSON.stringify({ messages: history })
        });
        const j = await res.json().catch(() => ({}));
        typing.remove();
        const reply = (res.ok && j.reply) ? j.reply : I18n.t('ai_err');
        addBubble(msgs, 'bot', reply);
        if (res.ok && j.reply) history.push({ role: 'assistant', content: j.reply });
      } catch (e) {
        typing.remove(); addBubble(msgs, 'bot', I18n.t('ai_err'));
      }
      sendBtn.disabled = false; input.focus();
    }

    function openSuggest() {
      const sb = UI.el('div', { class: 'modal-backdrop' });
      const sclose = () => sb.remove();
      sb.onclick = (e) => { if (e.target === sb) sclose(); };
      const ta = UI.el('textarea', { class: 'fld', placeholder: I18n.t('ai_suggest_ph'), maxlength: '500' });
      const err = UI.el('p', { class: 'auth-err' });
      const ok = UI.el('button', { class: 'btn', onclick: saveSuggest }, I18n.t('ai_suggest_send'));
      const box = UI.el('div', { class: 'modal' }, [
        UI.el('h3', null, I18n.t('ai_suggest')),
        UI.el('div', { class: 'field' }, [ta]), err,
        UI.el('div', { class: 'flex-between', style: 'justify-content:flex-end;gap:10px' }, [
          UI.el('button', { class: 'btn btn-ghost', onclick: sclose }, I18n.t('ai_cancel')), ok
        ])
      ]);
      sb.appendChild(box); document.body.appendChild(sb);
      setTimeout(() => ta.focus(), 60);
      async function saveSuggest() {
        const text = (ta.value || '').trim();
        if (!text) { ta.focus(); return; }
        ok.disabled = true; ok.textContent = '…';
        try {
          const db = Auth.getDb();
          await db.collection('suggestions').add({
            text: text,
            name: ((Auth.member && Auth.member()) || {}).name || '',
            phone: (Auth.phone && Auth.phone()) || '',
            at: firebase.firestore.FieldValue.serverTimestamp()
          });
          sclose();
          addBubble(msgs, 'bot', I18n.t('ai_suggest_sent'));
        } catch (e) { err.textContent = e.message || 'Error'; ok.disabled = false; ok.textContent = I18n.t('ai_suggest_send'); }
      }
    }
  }

  function init() {
    ensureFab();
    try {
      if (window.firebase && firebase.auth) firebase.auth().onAuthStateChanged(() => {
        [400, 1500, 3000].forEach((d) => setTimeout(ensureFab, d));
      });
    } catch (e) {}
    window.addEventListener('hashchange', ensureFab);
    if (window.I18n && I18n.onChange) I18n.onChange(ensureFab);
  }

  /* ---- Reusable AI helper for OTHER modules ----
     window.AI.ask(prompt, {system}) → Promise<string reply>
     window.AI.available() → bool (member + signed in)
     window.AI.button(getPrompt, onReply, label) → a ✨ button node
     Lets any feature embed a one-tap AI action (suggest poll options,
     draft an event, summarize chat, etc.) using the same worker. */
  async function ask(prompt, opts) {
    opts = opts || {};
    const msgs = [];
    if (opts.system) msgs.push({ role: 'system', content: opts.system });
    msgs.push({ role: 'user', content: String(prompt || '') });
    const tk = await firebase.auth().currentUser.getIdToken();
    const res = await fetch(AI_WORKER + '/chat', {
      method: 'POST', headers: { Authorization: 'Bearer ' + tk, 'Content-Type': 'application/json' },
      body: JSON.stringify({ messages: msgs })
    });
    const j = await res.json().catch(() => ({}));
    if (!res.ok || !j.reply) throw new Error(j.error || 'ai');
    return j.reply;
  }
  function aiButton(getPrompt, onReply, label, opts) {
    const b = UI.el('button', { class: 'btn btn-ghost ai-mini', onclick: async () => {
      if (!isMember()) return;
      const orig = b.textContent; b.disabled = true; b.textContent = '✨ ' + I18n.t('ai_thinking');
      try { const r = await ask(getPrompt(), opts); onReply(r, b); }
      catch (e) { onReply(null, b); }
      b.disabled = false; b.textContent = orig;
    } }, '✨ ' + (label || I18n.t('ai_help')));
    return b;
  }

  I18n.extend({
    ar: { ai_help: 'مساعدة ذكية', ai_suggest_ideas: 'اقترح أفكارًا', ai_improve: 'حسّن الصياغة',
      ai_none: 'لا يوجد رد، حاول مجددًا' },
    en: { ai_help: 'AI help', ai_suggest_ideas: 'Suggest ideas', ai_improve: 'Improve wording',
      ai_none: 'No reply, try again' }
  });

  window.AI = {
    ask: ask,
    available: function () { return isMember() && !!(window.firebase && firebase.auth && firebase.auth().currentUser); },
    button: aiButton
  };
  window.AIAssistant = { refresh: ensureFab };
  if (document.readyState !== 'loading') init();
  else document.addEventListener('DOMContentLoaded', init);
})();
