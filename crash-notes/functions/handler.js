import { maxBytes, parseNote } from './note.js';

export function handler(save) {
  return async (req, res) => {
    try {
      if (req.method !== 'POST') return res.status(405).end();
      if (!/^text\/plain(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(req.get('content-type'))) {
        return res.status(415).end();
      }
      if (req.rawBody.length > maxBytes) return res.status(413).end();
      const note = parseNote(req.rawBody.toString('utf8'));
      if (!note) return res.status(400).end();
      return res.status(await save(note) ? 204 : 429).end();
    } catch {
      console.error('Crash note processing failed');
      return res.status(503).end();
    }
  };
}

export const origins = [
  'https://app.dart-pdf.com',
  'https://dartpdf-app.web.app',
  'https://app-nightly.dart-pdf.com',
  'https://app.dart-cad.com',
  'https://dartcad-app.web.app',
];
