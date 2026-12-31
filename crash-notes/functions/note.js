export const maxBytes = 4096;

const vendors = new Map([
  ['10de', 'NVIDIA'], ['1002', 'AMD'], ['1022', 'AMD'], ['8086', 'Intel'],
  ['5143', 'Qualcomm'], ['4d4f', 'Qualcomm'], ['1414', 'Microsoft'],
]);
const appLine = /^App: (\d{1,3}\.\d{1,3}\.\d{1,3}) \((\d{1,6})\), (Microsoft Store|Direct download|Nightly)$/;
const windowsLine = /^Windows: (\d{1,3}(?:\.\d{1,6}){3}), (x64|arm64)$/;
const graphicsLine = /^Graphics: (NVIDIA|AMD|Intel|Qualcomm|Microsoft|Other) ([a-f0-9]{4}):([a-f0-9]{4}), driver (\d{1,5}(?:\.\d{1,5}){3})$/;
const frame = /^(?:other|(?=[a-z0-9_.-]{1,40}\+)[a-z0-9_.-]*\.(?:dll|exe|drv))\+0x(?:0|[1-9a-f][0-9a-f]{0,7})$/;

export function parseNote(text) {
  // Every legal character is one UTF-8 byte.
  if (typeof text !== 'string' || text.length > maxBytes || /[^\x20-\x7e\n]/.test(text)) return null;
  const [header, app, os, gpu, stop, where, ...frames] = text.split('\n');
  if (header !== 'DartPDF crash note 1' || where !== 'Where:' ||
      frames.length < 1 || frames.length > 32 || !frames.every(f => frame.test(f))) return null;

  const a = appLine.exec(app);
  const w = windowsLine.exec(os);
  const s = /^Stopped: ([a-f0-9]{8})$/.exec(stop);
  if (!a || !w || !s) return null;

  let graphics = 'unknown';
  if (gpu !== 'Graphics: unknown') {
    const g = graphicsLine.exec(gpu);
    if (!g || g[1] !== (vendors.get(g[2]) ?? 'Other')) return null;
    graphics = g[2] + ':' + g[3] + ' ' + g[4];
  }
  return {
    version: a[1], build: a[2], source: a[3], windows: w[1], arch: w[2],
    graphics, code: s[1], frames,
  };
}
