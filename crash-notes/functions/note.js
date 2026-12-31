export const maxBytes = 4096;

const vendors = new Map([
  ['10de', 'NVIDIA'], ['1002', 'AMD'], ['1022', 'AMD'], ['8086', 'Intel'],
  ['5143', 'Qualcomm'], ['4d4f', 'Qualcomm'], ['1414', 'Microsoft'],
]);

const appLine = /^App: (\d{1,3}\.\d{1,3}\.\d{1,3}) \((\d{1,6})\), (Microsoft Store|App Store|Google Play|Snap|Flatpak|Direct download|Web|Nightly)$/;
const nativeLine = /^System: (Windows|macOS|Linux|iOS|iPadOS|Android) (\d{1,3}(?:\.\d{1,6}){0,3}), (x64|arm64|arm)$/;
const webLine = /^System: Web (Chrome|Edge|Firefox|Safari|Other) (\d{1,4})$/;
const pci = /^(NVIDIA|AMD|Intel|Qualcomm|Microsoft|Other) ([a-f0-9]{4}):([a-f0-9]{4})(?:, driver (\d{1,5}(?:\.\d{1,5}){3}))?$/;
const signal = /^(?:SIGSEGV|SIGBUS|SIGABRT|SIGILL|SIGFPE|SIGTRAP|SIGSYS|SIGKILL)$/;
const javaClass = /^(?:[a-z][a-z0-9_]{0,30}\.){1,8}[A-Z][A-Za-z0-9]{0,60}(?:Exception|Error)$/;

function parseGraphics(value) {
  if (value === 'unknown' || /^Apple [AM]\d{1,2}(?: (?:Pro|Max|Ultra))?$/.test(value)) return value;
  const g = pci.exec(value);
  if (!g || g[1] !== (vendors.get(g[2]) ?? 'Other')) return null;
  return g[2] + ':' + g[3] + (g[4] ? ' ' + g[4] : '');
}

function nativeFrame(app, system, frame) {
  // Apple and ELF names may contain '+'. Only the final delimiter starts the offset.
  const at = frame.lastIndexOf('+0x');
  if (at < 1 || at > 64 || !/^(?:0|[1-9a-f][0-9a-f]{0,7})$/.test(frame.slice(at + 3))) return false;
  const name = frame.slice(0, at);
  if (name === 'other') return true;
  if (system === 'Windows') return at <= 40 && /^[a-z0-9_.-]*\.(dll|exe|drv)$/.test(name);
  if (!/^[A-Za-z0-9_.+-]+$/.test(name)) return false;
  switch (system) {
    case 'macOS':
    case 'iOS':
    case 'iPadOS':
      return !name.includes('.') || name.endsWith('.dylib');
    case 'Linux':
      return name === (app === 'DartPDF' ? 'dart_pdf_editor_app' : 'dartcad') || /\.so(?:\.\d{1,4}){0,4}$/.test(name);
    case 'Android':
      return /^(app_process64|app_process32|linker64|linker)$/.test(name) ||
        /\.(so|odex|oat|apk|jar)$/.test(name);
    default:
      return false;
  }
}

function validStack(app, system, code, frames) {
  if (system === 'Web') {
    return code === 'error' && frames.every(f => /^[a-z0-9_.]{1,40}\.js:\d{1,8}:\d{1,8}$/.test(f));
  }
  if (system === 'Android' && javaClass.test(code)) {
    // A document filename followed by a line number also fits the Java alphabet.
    const file = /\.(?:pdf|dwg|dxf|dgn|step|stp|iges|igs|sat|sab|smt|smb|stl|obj|ply|svg):/i;
    return frames.every(f => !file.test(f) && /^[A-Za-z0-9_$.<>]{3,120}:\d{1,6}$/.test(f));
  }
  const validCode = system === 'Windows' ? /^[a-f0-9]{8}$/.test(code) : signal.test(code);
  return validCode && frames.every(f => nativeFrame(app, system, f));
}

export function parseNote(text) {
  // Every legal character is one UTF-8 byte.
  if (typeof text !== 'string' || text.length > maxBytes || /[^\x20-\x7e\n]/.test(text)) return null;
  const [header, release, os, gpu, stop, where, ...frames] = text.split('\n');
  const app = /^(DartPDF|DartCAD) crash note 1$/.exec(header)?.[1];
  if (!app || where !== 'Where:' ||
      frames.length < 1 || frames.length > 32 ||
      !gpu.startsWith('Graphics: ') || !stop.startsWith('Stopped: ')) return null;

  const a = appLine.exec(release);
  const native = nativeLine.exec(os);
  if (!a || (!native && !webLine.test(os))) return null;
  const system = native?.[1] ?? 'Web';
  if (system === 'Windows' && native[2].split('.').length !== 4) return null;
  const systemVersion = native ? system + ' ' + native[2] : os.slice('System: '.length);
  const graphics = parseGraphics(gpu.slice('Graphics: '.length));
  const code = stop.slice('Stopped: '.length);
  if (!graphics || !validStack(app, system, code, frames)) return null;
  return {
    app, version: a[1], build: a[2], source: a[3], system, systemVersion,
    arch: native?.[3] ?? 'web', graphics, code, frames,
  };
}
