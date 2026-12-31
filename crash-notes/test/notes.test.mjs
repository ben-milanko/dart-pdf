import test from 'node:test';
import assert from 'node:assert/strict';
import { parseNote } from '../functions/note.js';
import { handler, origins } from '../functions/handler.js';
import { crashId, recordNote } from '../functions/store.js';

const lines = [
  'DartPDF crash note 1',
  'App: 16.7.1 (65), Microsoft Store',
  'System: Windows 10.0.26100.2894, x64',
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
    app: 'DartPDF', version: '16.7.1', build: '65', source: 'Microsoft Store',
    system: 'Windows', systemVersion: 'Windows 10.0.26100.2894', arch: 'x64', graphics: '10de:2504 31.0.15.3623',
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
    ['DartPDF', 'DartPDFDartCAD'], ['DartPDF', 'DartCad'], ['DartPDF', 'DartPDD'],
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
  const second = { ...first, systemVersion: 'Windows 11.0.0.0', graphics: 'unknown', frames: [...first.frames] };
  second.frames[5] = 'other+0x1';
  await recordNote(db, first, start);
  await recordNote(db, second, next);
  assert.equal(db.docs.size, 3);
  assert.match(crashId(first), /^[0-9a-f]{32}$/);
  const crash = db.docs.get('crashes/' + crashId(first));
  assert.equal(crash.count, 2);
  assert.deepEqual(crash.frames, first.frames);
  assert.deepEqual(crash.systems, { [note.systemVersion]: 1, [second.systemVersion]: 1 });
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
    await recordNote(db, { ...note, systemVersion: 'Windows 10.0.0.' + i, graphics: '10de:2504 1.0.0.' + i }, start);
  }
  await recordNote(db, { ...note, systemVersion: 'Windows 10.0.0.0', graphics: '10de:2504 1.0.0.0' }, start);
  const crash = db.docs.get('crashes/' + crashId(note));
  for (const map of [crash.systems, crash.graphics]) {
    assert.equal(Object.keys(map).length, 41);
    assert.equal(map.other, 2);
  }
  assert.equal(crash.systems['Windows 10.0.0.0'], 2);
  assert.equal(crash.graphics['10de:2504 1.0.0.0'], 2);
});

test('otherwise identical notes have separate app totals and one daily cap', async () => {
  const db = database();
  const cad = parseNote(body.replace('DartPDF', 'DartCAD'));
  assert.deepEqual(cad, { ...note, app: 'DartCAD' });
  assert.notEqual(crashId(note), crashId(cad));
  db.docs.set('days/2026-12-31', { count: 998 });
  for (const input of [note, cad]) assert.equal(await recordNote(db, input, start), true);
  for (const input of [note, cad]) {
    const crash = db.docs.get('crashes/' + crashId(input));
    assert.equal(crash.app, input.app);
    assert.equal(crash.count, 1);
    assert.equal(await recordNote(db, input, start), false);
  }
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

const cases = [
  ['Windows 10.0.26100.2894, x64', 'Microsoft Store', 'c0000005', 'a.dll+0x1'],
  ['macOS 15.1, arm64', 'App Store', 'SIGBUS', 'libc++.1.dylib+0x2'],
  ['iOS 18, arm64', 'App Store', 'SIGABRT', 'Flutter+0xa'],
  ['iPadOS 18.0.1, arm64', 'Nightly', 'SIGILL', 'App_1+0x0'],
  ['Linux 6.1.0, x64', 'Flatpak', 'SIGSEGV', 'libc++.so.1.2.3.4+0x3'],
  ['Linux 6, arm', 'Snap', 'SIGFPE', 'dart_pdf_editor_app+0x4'],
  ['Android 15, arm', 'Direct download', 'SIGSYS', 'base.apk+0xf'],
  ['Android 16, arm64', 'Google Play', 'java.lang.IllegalStateException', 'com.foo.A$B.<init>:12'],
  ['Web Chrome 143', 'Web', 'error', 'main.dart.js:100:2'],
];

function sample([os, source, code, frame]) {
  return withFrames([frame]).replace('Microsoft Store', source)
    .replace(lines[2], 'System: ' + os).replace('c0000005', code);
}

for (const entry of cases) {
  const [os, source, code, frame] = entry;
  test(os + ' ' + code + ' accepts only matching stack lines', () => {
    const input = sample(entry);
    const parsed = parseNote(input);
    assert.equal(parsed.system, os.split(' ')[0]);
    assert.equal(parsed.systemVersion, os.split(',')[0]);
    assert.equal(parsed.arch, os.split(', ')[1] ?? 'web');
    assert.equal(parsed.source, source);
    assert.equal(parsed.code, code);
    assert.deepEqual(parsed.frames, [frame]);
    for (const bad of ['/home/sam/' + frame, 'Sam\\' + frame, 'Sam.pdf+0x1', 'Sam.pdf:1',
      'Sam.pdf', 'Please open this file.', os.startsWith('Windows') ? 'lib.so+0x1' : 'a.dll+0x1',
      code === 'error' ? 'other+0x0' : 'main.js:1:1']) {
      assert.equal(parseNote(input + '\n' + bad), null, bad);
    }
    assert.equal(parseNote(input.replace(code, code === 'error' ? 'SIGBUS' : 'error')), null);
  });
}

test('Linux accepts only the reporting app’s main executable', () => {
  const pdf = sample(cases[5]);
  const cad = pdf.replace('DartPDF', 'DartCAD');
  assert.ok(parseNote(pdf));
  assert.equal(parseNote(cad), null);
  assert.ok(parseNote(cad.replace('dart_pdf_editor_app', 'dartcad')));
  assert.equal(parseNote(pdf.replace('dart_pdf_editor_app', 'dartcad')), null);
});

test('Java frames allow common method names and reject filename suffixes for both apps', () => {
  for (const app of ['DartPDF', 'DartCAD']) {
    const input = sample(cases[7]).replace('DartPDF', app);
    assert.ok(parseNote(input));
    for (const method of ['step', 'obj', 'sat', 'ply', 'svg']) {
      assert.ok(parseNote(input + '\ncom.example.Runner.' + method + ':12'), method);
    }
    for (const ext of ['pdf', 'dwg', 'dxf', 'dgn', 'stp', 'iges', 'igs',
      'sab', 'smt', 'smb', 'stl', 'DwG']) {
      assert.equal(parseNote(input + '\nSample.' + ext + ':12'), null, ext);
    }
  }
});

test('graphics, browsers and native module variants', () => {
  for (const gpu of ['Apple A18', 'Apple M3 Pro', 'Apple M4 Max', 'Apple M1 Ultra', 'Intel 8086:0001']) {
    assert.ok(parseNote(body.replace(lines[3], 'Graphics: ' + gpu)));
  }
  for (const gpu of ['Apple X9', 'Apple M123', 'Apple M2 Lite', 'Other 8086:0001']) {
    assert.equal(parseNote(body.replace(lines[3], 'Graphics: ' + gpu)), null);
  }
  for (const browser of ['Edge', 'Safari', 'Firefox', 'Other']) {
    assert.ok(parseNote(sample(cases[8]).replace('Chrome', browser)));
  }
  for (const mod of ['linker', 'linker64', 'app_process32', 'app_process64', 'a.so', 'a.jar', 'a.oat', 'a.odex']) {
    assert.ok(parseNote(sample(cases[6]) + '\n' + mod + '+0x1'));
  }
});

test('reject mismatched and malformed systems, stops and stacks', () => {
  for (const [i, before, after] of [
    [0, 'System: Windows ', 'Windows: '], [0, '10.0.26100.2894', '10.0.1'],
    [1, '15.1', '1.2.3.4.5'], [1, 'SIGBUS', 'java.lang.AssertionError'],
    [2, 'Flutter', 'a'.repeat(65)], [3, 'App_1', 'file.pdf'],
    [4, '.1.2.3.4+', '.1.2.3.4.5+'], [6, 'SIGSYS', 'java.lang.AssertionError'],
    [7, ':12', ':1234567'], [7, 'IllegalStateException', 'illegalException'],
    [7, 'IllegalStateException', 'BadClass'], [7, 'java.lang.', 'a.'.repeat(9)],
    [8, '143', '12345'], [8, '143', '143, x64'], [8, 'Chrome', 'Opera'],
    [8, 'main.dart.js', 'main.js.pdf'], [8, ':100:', ':123456789:'],
  ]) assert.equal(parseNote(sample(cases[i]).replace(before, after)), null, after);
  assert.equal(parseNote(sample(cases[7]) + '\nother+0x1'), null);
  assert.equal(parseNote(sample(cases[6]) + '\ncom.foo.Bar:2'), null);
});

test('4096-byte near misses, including repeated delimiters and long class names', () => {
  for (const entry of cases) {
    for (const unit of ['a.', '+0x', '.so.1234', 'A', '1']) {
      for (const target of [entry[2], entry[3]]) {
        const input = sample(entry);
        const size = 4096 - input.length + target.length;
        const bad = input.replace(target, unit.repeat(size).slice(0, size - 1) + '!');
        assert.equal(Buffer.byteLength(bad), 4096);
        assert.equal(parseNote(bad), null);
      }
    }
  }
});

test('system family separates crashes and browser versions share a total', async () => {
  const db = database();
  assert.notEqual(crashId(note), crashId({ ...note, system: 'Linux' }));
  const web = parseNote(sample(cases[8]));
  await recordNote(db, web, start);
  await recordNote(db, { ...web, systemVersion: 'Web Edge 142' }, start);
  const crash = db.docs.get('crashes/' + crashId(web));
  assert.equal(crash.system, 'Web');
  assert.equal(crash.arch, 'web');
  assert.deepEqual(crash.systems, { 'Web Chrome 143': 1, 'Web Edge 142': 1 });
});

test('CORS allowlist contains exactly the five web origins', () => {
  assert.deepEqual(origins, [
    'https://app.dart-pdf.com', 'https://dartpdf-app.web.app', 'https://app-nightly.dart-pdf.com',
    'https://app.dart-cad.com', 'https://dartcad-app.web.app',
  ]);
});
