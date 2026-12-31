import test from 'node:test';
import assert from 'node:assert/strict';
import { parseNote } from '../functions/note.js';
import { handler } from '../functions/handler.js';
import { crashId, recordNote } from '../functions/store.js';

const lines = [
  'DartPDF crash note 1',
  'App: 16.7.1 (65), Microsoft Store',
  'Windows: 10.0.26100.2894, x64',
  'Graphics: NVIDIA 10de:2504, driver 31.0.15.3623',
  'Stopped: c0000005',
  'Where:',
  'flutter_windows.dll+0x12ab34',
  'dart_pdf_editor_app.exe+0x1f20',
];
const body = lines.join('\n');
const note = parseNote(body);
const withFrames = frames => [...lines.slice(0, 6), ...frames].join('\n');

test('format 1', () => {
  assert.deepEqual(note, {
    version: '16.7.1', build: '65', source: 'Microsoft Store',
    windows: '10.0.26100.2894', arch: 'x64', graphics: '10de:2504 31.0.15.3623',
    code: 'c0000005', frames: lines.slice(6),
  });
  for (const source of ['Direct download', 'Nightly']) {
    const text = body.replace(lines[3], 'Graphics: unknown').replace('x64', 'arm64')
      .replace('Microsoft Store', source);
    assert.equal(parseNote(text).graphics, 'unknown');
  }
  assert.ok(parseNote(withFrames(['other+0x0', ...Array(31).fill('a'.repeat(36) + '.drv+0xffffffff')])));
});

test('vendor names are determined by the PCI id', () => {
  for (const [id, vendor] of Object.entries({
    '1002': 'AMD', '1022': 'AMD', '8086': 'Intel', '5143': 'Qualcomm',
    '4d4f': 'Qualcomm', '1414': 'Microsoft', 'ffff': 'Other', '10de': 'NVIDIA',
  })) {
    const input = body.replace('NVIDIA 10de', vendor + ' ' + id);
    assert.ok(parseNote(input));
    assert.equal(parseNote(input.replace(vendor, vendor === 'Other' ? 'AMD' : 'Other')), null);
  }
});

test('reject malformed lines, extra data and free text', () => {
  for (const field of ['DartPDF', '16.7.1', '65', 'Microsoft Store', '10.0.26100.2894',
    'x64', 'NVIDIA', '10de', '2504', '31.0.15.3623', 'c0000005', 'Where:', 'flutter_windows', '12ab34']) {
    assert.equal(parseNote(body.replace(field, 'This is a sentence.')), null, field);
  }
  for (const [field, bad] of [
    ['note 1', 'note 2'], ['16.7.1', '1000.0.0'], ['16.7.1', '1.2'], ['65', '1234567'],
    ['Microsoft Store', 'Store'], ['26100', '1234567'], ['10.0.', '1000.0.'], ['x64', 'x86'],
    ['10de', '10DE'], ['2504', '123'], ['NVIDIA', 'NVΙDIA'], ['31.0', '123456.0'],
    ['31.0.', '31.'], ['c0000005', 'C0000005'], ['c0000005', '1234567'], ['Where:', 'Where: '],
  ]) assert.equal(parseNote(body.replace(field, bad)), null, bad);

  for (const f of ['C:\\Users\\Sam\\a.dll+0x1', '/home/sam/a.dll+0x1', 'a.pdf+0x1',
    'A.dll+0x1', 'a.dll+0xA', 'other+0x01', 'other+0x', 'other+0x123456789',
    'a'.repeat(37) + '.exe+0x0', 'other', 'other+0x0\u0000']) {
    assert.equal(parseNote(withFrames([f])), null, f);
  }
  for (const bad of [body.replaceAll('\n', '\r\n'), body + '\n', body + '\nMore:',
    '\ufeff' + body, body.repeat(30), withFrames([]), withFrames(Array(33).fill('other+0x1'))]) {
    assert.equal(parseNote(bad), null);
  }
});

function database() {
  const docs = new Map();
  return {
    docs, doc: path => path,
    runTransaction(fn) {
      let writing = false;
      return fn({
        get(path) {
          assert.equal(writing, false);
          return { data: () => structuredClone(docs.get(path)) };
        },
        set(path, data) {
          writing = true;
          docs.set(path, structuredClone(data));
        },
      });
    },
  };
}
const start = new Date('2026-12-31T23:59:59Z');
const next = new Date('2027-01-01T00:00:00Z');

test('group by first five frames, retain the original stack and roll expiry forward', async () => {
  const db = database();
  const first = { ...note, frames: Array(6).fill('other+0x0') };
  const second = { ...first, windows: '11.0.0.0', graphics: 'unknown', frames: [...first.frames] };
  second.frames[5] = 'other+0x1';
  await recordNote(db, first, start);
  await recordNote(db, second, next);
  assert.equal(db.docs.size, 3);
  assert.match(crashId(first), /^[0-9a-f]{32}$/);
  const crash = db.docs.get('crashes/' + crashId(first));
  assert.equal(crash.count, 2);
  assert.deepEqual(crash.frames, first.frames);
  assert.deepEqual(crash.windows, { [note.windows]: 1, [second.windows]: 1 });
  assert.deepEqual(crash.graphics, { [note.graphics]: 1, unknown: 1 });
  assert.equal(crash.firstDay, '2026-12-31');
  assert.equal(crash.lastDay, '2027-01-01');
  assert.equal(crash.expireAt.toISOString(), '2027-04-01T00:00:00.000Z');
  assert.equal(db.docs.get('days/2026-12-31').expireAt.toISOString(), '2027-03-31T00:00:00.000Z');
  second.frames[4] = 'other+0x1';
  assert.notEqual(crashId(first), crashId(second));
});

test('40 distinct keys plus overflow, existing keys still increment', async () => {
  const db = database();
  for (let i = 0; i < 42; i++) {
    await recordNote(db, { ...note, windows: '10.0.0.' + i, graphics: '10de:2504 1.0.0.' + i }, start);
  }
  await recordNote(db, { ...note, windows: '10.0.0.0', graphics: '10de:2504 1.0.0.0' }, start);
  const crash = db.docs.get('crashes/' + crashId(note));
  for (const map of [crash.windows, crash.graphics]) {
    assert.equal(Object.keys(map).length, 41);
    assert.equal(map.other, 2);
  }
  assert.equal(crash.windows['10.0.0.0'], 2);
  assert.equal(crash.graphics['10de:2504 1.0.0.0'], 2);
});

test('daily limit across crashes, no writes on refusal, reset at UTC midnight', async () => {
  const db = database();
  db.docs.set('days/2026-12-31', { count: 999 });
  assert.equal(await recordNote(db, note, start), true);
  const before = structuredClone(db.docs);
  assert.equal(await recordNote(db, { ...note, code: '00000000' }, start), false);
  assert.deepEqual(db.docs, before);
  assert.equal(await recordNote(db, note, next), true);
});

test('empty HTTP responses, only content type consulted, only fixed error logged', async t => {
  const logs = [];
  for (const method of ['log', 'error', 'debug', 'warn', 'info']) {
    t.mock.method(console, method, (...args) => logs.push(args));
  }
  const reads = [];
  async function check(status, { method = 'POST', type = 'text/plain', data = body } = {}) {
    const req = new Proxy({
      method, rawBody: Buffer.from(data),
      get(key) { reads.push(key); return type; },
    }, {
      get(target, key) {
        if (!Object.hasOwn(target, key)) reads.push(key);
        return target[key];
      },
    });
    let response;
    const res = { status(code) { return { end(...args) { response = [code, ...args]; } }; } };
    let calls = 0;
    await handler(async parsed => {
      calls++;
      assert.deepEqual(parsed, note);
      if (status === 503) throw new Error(body);
      return status !== 429;
    })(req, res);
    assert.deepEqual(response, [status]);
    assert.equal(calls, [204, 429, 503].includes(status) ? 1 : 0);
  }
  await check(405, { method: 'GET' });
  for (const type of [null, 'application/json', 'text/plainx', 'text/plain; charset=utf-16']) {
    await check(415, { type });
  }
  await check(413, { data: 'é'.repeat(2049) });
  await check(400, { data: 'x'.repeat(4096) });
  await check(400, { data: body + '\n' });
  await check(400, { data: Buffer.from([255]) });
  await check(204, { type: 'Text/Plain; charset=UTF-8' });
  await check(429);
  await check(503);
  assert.deepEqual([...new Set(reads)], ['content-type']);
  assert.deepEqual(logs, [['Crash note processing failed']]);
});
