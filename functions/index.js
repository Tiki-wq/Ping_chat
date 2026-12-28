import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { setGlobalOptions } from 'firebase-functions/v2';
import {
  onDocumentCreated,
  onDocumentDeleted,
  onDocumentUpdated,
} from 'firebase-functions/v2/firestore';

import { createPush } from './push.js';

initializeApp();
// A ceiling on how much can run at once, and so on what it can cost.
setGlobalOptions({ maxInstances: 10 });

const push = createPush(getFirestore(), getMessaging());

export const messageSent = onDocumentCreated(
  'conversations/{chatId}/messages/{messageId}',
  (event) =>
    push.messageSent(event.params.chatId, event.params.messageId, event.data.data()),
);

export const callStarted = onDocumentCreated('calls/{callId}', (event) =>
  push.callStarted(event.params.callId),
);

export const callChanged = onDocumentUpdated('calls/{callId}', (event) =>
  push.callChanged(event.params.callId, event.data.before.data(), event.data.after.data()),
);

// Runs when somebody joins a group call. Watching the chat itself would run
// for every message, read receipt and typing dot.
export const groupCallJoined = onDocumentCreated(
  'conversations/{chatId}/callers/{callerId}',
  (event) =>
    push.groupCallJoined(event.params.chatId, event.params.callerId, event.data.data()),
);

export const accountDeleted = onDocumentDeleted('users/{userId}', (event) =>
  push.accountDeleted(event.params.userId),
);
