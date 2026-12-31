import { createHash } from 'node:crypto';

export function crashId({ app, version, build, source, system, arch, code, frames }) {
  const key = [app, version, build, source, system, arch, code, ...frames.slice(0, 5)];
  return createHash('sha256').update(JSON.stringify(key)).digest('hex').slice(0, 32);
}

function increment(map = {}, key) {
  if (!Object.hasOwn(map, key) && Object.keys(map).length >= 40) key = 'other';
  return { ...map, [key]: (map[key] ?? 0) + 1 };
}

function expiry(day) {
  const date = new Date(day + 'T00:00:00Z');
  date.setUTCDate(date.getUTCDate() + 90);
  return date;
}

export function recordNote(db, note, now = new Date()) {
  const day = now.toISOString().slice(0, 10);
  const daily = db.doc('days/' + day);
  const crash = db.doc('crashes/' + crashId(note));
  return db.runTransaction(async tx => {
    const count = (await tx.get(daily)).data()?.count ?? 0;
    if (count >= 1000) return false;

    const old = (await tx.get(crash)).data();
    const { app, version, build, source, system, arch, code, frames } = note;
    // Transactions started on opposite sides of midnight can commit out of order.
    const lastDay = old?.lastDay > day ? old.lastDay : day;
    tx.set(daily, { count: count + 1, expireAt: expiry(day) });
    tx.set(crash, {
      app, version, build, source, system, arch, code, frames: old?.frames ?? frames,
      count: (old?.count ?? 0) + 1,
      systems: increment(old?.systems, note.systemVersion),
      graphics: increment(old?.graphics, note.graphics),
      firstDay: old?.firstDay < day ? old.firstDay : day,
      lastDay, expireAt: expiry(lastDay),
    });
    return true;
  });
}
