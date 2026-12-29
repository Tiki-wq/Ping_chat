// Decides who is told about what. Takes the database and the sender as
// arguments, so the tests can run without Firebase.

const RING_SECONDS = 40; // The app gives up ringing at about this time.
const DAY = 24 * 60 * 60;

const short = (text, max) => {
  const letters = [...text];
  return letters.length <= max ? text : `${letters.slice(0, max).join('')}…`;
};

const chunks = (list, size) =>
  Array.from({ length: Math.ceil(list.length / size) }, (_, i) =>
    list.slice(i * size, (i + 1) * size));

const PLAYS = {
  whot: '🃏 Whot',
  ludo: '🎲 Ludo',
  trivia: '🇳🇬 Naija trivia',
  song: '🎧 Guess the song',
  charades: '🎭 Pidgin charades',
  debate: '🍛 Jollof debate',
};

/** The same words the chat list uses. */
export function preview(message) {
  if (message.expiresAt) return 'Disappearing message';
  if (message.poll) return `📊 ${message.poll.question}`;
  if (message.event) return `📅 ${message.event.title}`;
  if (message.play) return PLAYS[message.play.kind] ?? '🎮 A game';
  if (message.text) return message.text;
  if (message.image) return 'Photo';
  if (message.sticker) return 'Sticker';
  if (message.gif) return 'GIF';
  return message.voice ? 'Voice message' : 'New message';
}

const nameIn = (chat, userId) => chat.names?.[userId] || 'Someone';

const groupTitle = (chat, readerId) =>
  short(
    chat.title ||
      chat.members.filter((id) => id !== readerId).map((id) => nameIn(chat, id)).join(', '),
    80,
  );

/** Muted and archived chats stay quiet. */
const wants = (chat) => (id) =>
  !(id in (chat.muted ?? {})) && !(id in (chat.archived ?? {}));

export function createPush(db, messaging, now = Date.now) {
  /** Leaves out the sender and everyone who blocked them. */
  async function readers(memberIds, senderId) {
    const others = memberIds.filter((id) => id !== senderId);
    if (others.length === 0) return [];
    const blocks = await db.getAll(
      ...others.map((id) => db.doc(`users/${id}/blocks/${senderId}`)),
    );
    return others.filter((_, i) => !blocks[i].exists);
  }

  async function devicesOf(userIds) {
    const found = await Promise.all(
      // Firestore compares with at most 30 values at once.
      chunks(userIds, 30).map((ids) =>
        db.collection('devices').where('uid', 'in', ids).get()),
    );
    return found.flatMap((result) => result.docs);
  }

  /** `write(userId)` gives the title and body that person sees. */
  async function notify(userIds, { conversationId, isCall, tag, id, ttl, write }) {
    if (userIds.length === 0) return;
    const devices = await devicesOf(userIds);
    const channelId = isCall ? 'calls' : 'messages';
    for (const some of chunks(devices, 500)) {
      const messages = some.map((device) => {
        const to = device.data().uid;
        return {
          token: device.id,
          // Chats that are hidden or locked on that phone say nothing.
          notification: (device.data().private ?? []).includes(conversationId)
            ? { title: 'Ping', body: isCall ? 'Incoming call' : 'New message' }
            : write(to),
          data: { type: isCall ? 'call' : 'message', conversationId, to },
          android: {
            priority: 'high',
            ttl: ttl * 1000,
            // A newer notification with the same tag replaces the older one.
            // The sound is only for Android 7, which has no channels.
            notification: { channelId, tag, sound: isCall ? 'ringtone' : 'default' },
          },
          apns: {
            headers: {
              'apns-priority': '10',
              'apns-expiration': String(Math.floor(now() / 1000) + ttl),
              'apns-collapse-id': id,
            },
            payload: { aps: { sound: 'default', 'thread-id': conversationId } },
          },
        };
      });
      const { responses } = await messaging.sendEach(messages);
      await Promise.all(
        responses.map((response, i) => {
          if (response.success) return null;
          // Ping was removed from that phone, or it has a new token.
          if (response.error?.code === 'messaging/registration-token-not-registered') {
            return some[i].ref.delete();
          }
          console.error('Not delivered:', response.error?.code);
          return null;
        }),
      );
    }
  }

  return {
    async messageSent(conversationId, messageId, message) {
      // "Changed the theme" and the like. Group calls have their own.
      if (message.notice) return;
      const chat = (await db.doc(`conversations/${conversationId}`).get()).data();
      if (!chat) return;
      const text = short(preview(message), 200);
      const sender = nameIn(chat, message.senderId);
      await notify(await readers(chat.members.filter(wants(chat)), message.senderId), {
        conversationId,
        isCall: false,
        tag: conversationId,
        id: messageId,
        ttl: 7 * DAY,
        write: (to) =>
          chat.isGroup
            ? { title: groupTitle(chat, to), body: `${sender}: ${text}` }
            : { title: sender, body: text },
      });
    },

    async callStarted(callId) {
      // Read again: the caller may have hung up before this ran.
      const call = (await db.doc(`calls/${callId}`).get()).data();
      if (call?.status !== 'ringing') return;
      const age = (now() - call.createdAt.toMillis()) / 1000;
      if (age > RING_SECONDS) return;
      await notify(await readers([call.calleeId], call.callerId), {
        conversationId: call.conversationId,
        isCall: true,
        tag: callId,
        id: callId,
        ttl: RING_SECONDS,
        write: () => ({
          title: call.callerName,
          body: `Incoming ${call.video ? 'video' : 'voice'} call`,
        }),
      });
    },

    async callChanged(callId, before, after) {
      if (before.status !== 'ringing') return;
      if (after.status !== 'missed' && after.status !== 'ended') return;
      await notify(await readers([after.calleeId], after.callerId), {
        conversationId: after.conversationId,
        isCall: false,
        tag: callId, // Takes the place of "Incoming call".
        id: callId,
        ttl: DAY,
        write: () => ({
          title: after.callerName,
          body: `Missed ${after.video ? 'video' : 'voice'} call`,
        }),
      });
    },

    async groupCallJoined(conversationId, callerId, caller) {
      const chat = (await db.doc(`conversations/${conversationId}`).get()).data();
      const call = chat?.groupCall;
      // Only the person who starts it makes phones ring, and only once.
      if (!call || call.id !== caller.callId || call.by !== callerId) return;
      if ((now() - call.startedAt.toMillis()) / 1000 > RING_SECONDS) return;
      const members = chat.members.filter((id) => !(id in (chat.muted ?? {})));
      await notify(await readers(members, callerId), {
        conversationId,
        isCall: true,
        tag: call.id,
        id: call.id,
        ttl: RING_SECONDS,
        write: (to) => ({
          title: groupTitle(chat, to),
          body: `${nameIn(chat, callerId)} started a ${call.video ? 'video' : 'voice'} call`,
        }),
      });
    },

    async accountDeleted(userId) {
      const devices = await devicesOf([userId]);
      await Promise.all(devices.map((device) => device.ref.delete()));
    },
  };
}
