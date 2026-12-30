'use strict';
/* Who may do what — the same policy as firestore.rules, in one place.
   allow(user, op, path, before, after) -> true | false | 'filter'
     op: get | list | create | update | delete
     'filter' (lists only): allowed, but each document is checked separately.    */
module.exports = function makeRules(store) {
  function who(user) {
    const m = user && user.phone ? store.get('members/' + user.phone) : null;
    const approved = !!m && (m.status === 'approved' || m.approved === true);
    const admin = approved && m.admin === true;
    return { me: user && user.uid, ph: user && user.phone, member: m, approved, admin,
      requests: admin || (approved && !!m.perms && m.perms.requests === true) };
  }

  function allow(user, op, path, before, after) {
    const w = who(user), { me, ph, approved, admin } = w;
    const [col, id, sub, subId] = path.split('/');
    const read = op === 'get' || op === 'list';
    const owns = (d, uidKey, phoneKey) => !!d && ((!!me && d[uidKey] === me) || (!!ph && d[phoneKey] === ph));

    if (col === 'config' && !sub) return op === 'get' || admin;     // pause screen must show before login
    if (!me) return false;

    switch (sub ? col + '/' + sub : col) {
      case 'members':
        if (op === 'get') return id === ph || w.requests;
        if (op === 'list') return w.requests;
        // A newcomer may only file a plain "pending" request for their own number.
        if (op === 'create') return admin || (w.requests && !after.admin && !hasPerms(after)) ||
          (id === ph && after.status === 'pending' && !after.admin && !hasPerms(after) && !('approved' in after));
        if (op === 'update') return admin || (w.requests && before.status === 'pending' && !after.admin && !hasPerms(after));
        return admin || (w.requests && before.status === 'pending') || id === ph;

      case 'uidmap':
        if (read) return admin;
        if (op === 'delete') return admin || id === ph;
        return id === ph && after.uid === me;

      case 'directory':
        if (read) return approved;
        if (op === 'delete') return admin || id === me || id === ph;
        // Members edit their own card, but can't hand themselves a role badge.
        return admin || (approved && id === me &&
          (!['admin', 'coadmin'].includes(after.role) || after.role === (before && before.role) || after.role === roleOf(w)));

      case 'messages':
        if (read) return approved;
        if (op === 'create') return approved && owns(after, 'uid', 'phone');
        return op === 'delete' && admin;

      case 'dms': {
        const inIt = (d) => !!d && Array.isArray(d.members) && d.members.includes(me);
        if (op === 'list') return approved && 'filter';
        if (op === 'get') return approved && inIt(before);
        if (op === 'delete') return admin;
        if (!approved || !inIt(after) || after.members.length !== 2) return false;
        const flag = (d, uid) => !!(d && d.admins && d.admins[uid]);
        const other = after.members.find((u) => u !== me);
        if (op === 'update' && JSON.stringify(before.members) !== JSON.stringify(after.members)) return false;
        if (op === 'update' && !inIt(before)) return false;
        return flag(after, other) === flag(before, other) && (admin || flag(after, me) === flag(before, me)) &&
          Object.keys(after.admins || {}).every((u) => after.members.includes(u));
      }
      case 'dms/msgs': {
        const t = store.get('dms/' + id);
        const inThread = approved && !!t && t.members.includes(me);
        if (read) return inThread;
        if (op === 'create') return inThread && after.uid === me && (!after.admin || admin);
        return op === 'delete' && (admin || (approved && before.uid === me));
      }

      case 'checkins':
        if (read) return approved;
        if (op === 'create') return approved && owns(after, 'uid', 'phone');
        return admin || (approved && owns(before, 'uid', 'phone') && (op === 'delete' || owns(after, 'uid', 'phone')));

      case 'splits': case 'polls':                                    // anyone may tick "paid" / vote
        if (read || op === 'update') return approved;
        if (op === 'create') return approved && owns(after, 'byUid', 'phone');
        return admin || (approved && owns(before, 'byUid', 'phone'));

      case 'events':
        if (read) return approved;
        if (op === 'create') return approved && owns(after, 'byUid', 'phone');
        return admin || (approved && owns(before, 'byUid', 'phone'));

      case 'suggestions':
        return op === 'create' ? approved && after.phone === ph : op !== 'update' && admin;
      case 'reports': case 'errors':
        return op === 'create' ? approved : op !== 'update' && admin;
      case 'giftcodes':
        return admin;

      case 'fcmTokens':
        if (read) return admin;
        return op === 'delete' ? admin || id === me : approved && id === me;

      case 'balootTables':
        return approved && (op !== 'delete' || before.hostUid === me || admin);
      case 'balootTables/priv': {
        if (!read) return approved;
        if (op === 'list') return approved && 'filter';
        const t = store.get('balootTables/' + id) || {};
        return approved && (subId === me || t.practice === true || (subId === 'deck' && t.hostUid === me));
      }

      // Members open rooms; a visitor who has the code may join under a name and buzz.
      case 'buzzer':
        if (op === 'get') return true;
        if (op === 'create') return approved && after.hostUid === me;
        if (op === 'update') return approved || joins(before, after, me);
        return approved && (op === 'list' || before.hostUid === me || admin);
      case 'buzzer/buzzes': {
        if (read) return true;
        const room = store.get('buzzer/' + id);
        if (op === 'create') return !!room && after.uid === me && Object.keys(after).every((k) => ['uid', 'name', 'round', 'at'].includes(k)) &&
          typeof after.name === 'string' && after.name.length <= 40;
        return op === 'delete' && approved && (!room || room.hostUid === me);
      }
      default: return false;                                          // unknown collection = closed
    }
  }
  /** Only my own entry in `players` changed, and it's a short name (or gone). */
  function joins(before, after, me) {
    const rest = ({ players, ...d }) => { const { [me]: name, ...others } = players || {}; return JSON.stringify([d, others]); };
    const name = (after.players || {})[me] ?? '';
    return rest(before) === rest(after) && typeof name === 'string' && name.length <= 40;
  }
  const hasPerms = (d) => !!d.perms && Object.keys(d.perms).length > 0;
  const roleOf = (w) => (w.admin ? 'admin' : w.requests ? 'coadmin' : undefined);
  return { allow, who };
};
