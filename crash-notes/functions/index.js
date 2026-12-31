import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { onRequest } from 'firebase-functions/v2/https';
import { handler, origins } from './handler.js';
import { recordNote } from './store.js';

const db = getFirestore(initializeApp(), 'crash-notes');

export const crashNotes = onRequest({
  region: 'us-central1',
  memory: '256MiB',
  cpu: 'gcf_gen1',
  concurrency: 1,
  maxInstances: 1,
  minInstances: 0,
  timeoutSeconds: 10,
  invoker: 'public',
  cors: origins,
}, handler(note => recordNote(db, note)));
