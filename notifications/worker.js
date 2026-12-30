import { DurableObject } from 'cloudflare:workers';
import { encrypt, fromB64, newVapid, sign } from './push.js';

// Ping calls this after a message is sent or a call is placed. It checks in
// Firebase that the message or call is real and that the sender is in the
// chat, then wakes up the phones of the other people.
//
//   GET  /key                          public key for turning notifications on
//   POST /subscribe    {endpoint, keys}   this device wants notifications
//   POST /unsubscribe  {endpoint}
//   POST /notify       {chat, message} or {call}
//   POST /relay                        a login for the call relay

const MAX_DEVICES = 10;

// The push services of the browsers. Nothing else is ever contacted.
const services = /(^|\.)(googleapis\.com|google\.com|push\.apple\.com|mozilla\.com|windows\.com)$/;

/** One per person, plus one that keeps the signing key. */
export class Box extends DurableObject {
  async vapid() {
    let vapid = await this.ctx.storage.get('vapid');
    if (!vapid) {
      vapid = await newVapid();
      await this.ctx.storage.put('vapid', vapid);
    }
    return vapid;
  }

  async add(device) {
    const devices = (await this.ctx.storage.get('devices')) ?? [];
    const others = devices.filter((d) => d.endpoint !== device.endpoint);
    await this.ctx.storage.put('devices', [device, ...others].slice(0, MAX_DEVICES));
  }

  async remove(endpoints) {
    const devices = (await this.ctx.storage.get('devices')) ?? [];
    await this.ctx.storage.put('devices', devices.filter((d) => !endpoints.includes(d.endpoint)));
  }

  /** A login for the call relay. The same one is given for half a day. */
  async relay(me) {
    const kept = await this.ctx.storage.get('relay');
    if (kept && kept.key === this.env.RELAY_ID && kept.until > Date.now()) return kept.answer;
    const response = await fetch(`${this.env.RELAY_API ?? 'https://rtc.live.cloudflare.com'}` +
      `/v1/turn/keys/${this.env.RELAY_ID}/credentials/generate-ice-servers`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${this.env.RELAY_KEY}`,
        'content-type': 'application/json',
      },
      // Longer than it is given out, so it never ends during a call.
      body: JSON.stringify({ ttl: 24 * 3600, customIdentifier: me.slice(0, 64) }),
    });
    if (!response.ok) {
      console.log('relay refused', response.status, await response.text());
      return null;
    }
    const { iceServers } = await response.json();
    const servers = [iceServers].flat().map((server) => ({
      ...server,
      // Browsers never open port 53, and only wait for it.
      urls: [server.urls].flat().filter((url) => !/:53(\?|$)/.test(url)),
    })).filter((server) => server.urls.length);
    const until = Date.now() + 12 * 3600e3;
    const answer = { iceServers: servers, until };
    await this.ctx.storage.put('relay', { key: this.env.RELAY_ID, until, answer });
    return answer;
  }

  /** True the first time only, so nothing is announced twice. */
  async isNew(id) {
    const seen = (await this.ctx.storage.get('seen')) ?? [];
    if (seen.includes(id)) return false;
    await this.ctx.storage.put('seen', [id, ...seen].slice(0, 100));
    return true;
  }

  async push(message, options, vapid) {
    const devices = (await this.ctx.storage.get('devices')) ?? [];
    const text = JSON.stringify(message);
    const gone = [];
    await Promise.all(devices.map(async (device) => {
      try {
        const answer = await fetch(device.endpoint, {
          method: 'POST',
          headers: {
            authorization: await sign(vapid, device.endpoint, this.env.SITE),
            'content-encoding': 'aes128gcm',
            'content-type': 'application/octet-stream',
            ttl: String(options.ttl),
            urgency: 'high',
          },
          body: await encrypt(device.keys, text),
        });
        // The browser has thrown this subscription away.
        if (answer.status === 404 || answer.status === 410) gone.push(device.endpoint);
        else if (!answer.ok) console.log('push refused', answer.status, await answer.text());
      } catch (error) {
        console.log('push failed', String(error));
      }
    }));
    if (gone.length) await this.remove(gone);
    return devices.length;
  }
}

class Refused extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

let googleKeys = null;

async function keyOf(kid, env) {
  if (!googleKeys || googleKeys.until < Date.now() || !googleKeys.byId[kid]) {
    const answer = await fetch(env.KEYS_URL ??
      'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com');
    const { keys } = await answer.json();
    googleKeys = {
      until: Date.now() + 3600e3,
      byId: Object.fromEntries(keys.map((k) => [k.kid, k])),
    };
  }
  return googleKeys.byId[kid];
}

let supabaseKeys = null;

async function supabaseKeyOf(kid, env) {
  if (!supabaseKeys || supabaseKeys.until < Date.now() || !supabaseKeys.byId[kid]) {
    const answer = await fetch(`${env.SUPABASE_URL}/auth/v1/.well-known/jwks.json`);
    const { keys } = await answer.json();
    supabaseKeys = {
      until: Date.now() + 600e3,
      byId: Object.fromEntries(keys.map((k) => [k.kid, k])),
    };
  }
  return supabaseKeys.byId[kid];
}

const isFromSupabase = (token, env) => {
  try {
    const claims = JSON.parse(new TextDecoder().decode(fromB64(token.split('.')[1])));
    return !!env.SUPABASE_URL && claims.iss === `${env.SUPABASE_URL}/auth/v1`;
  } catch {
    return false;
  }
};

/** Checks the sign-in of Supabase. Returns the id that Ping uses. */
async function whoIsSupabase(token, env) {
  try {
    const [head, body, signature] = token.split('.');
    const read = (part) => JSON.parse(new TextDecoder().decode(fromB64(part)));
    const { alg, kid } = read(head);
    const claims = read(body);
    const jwk = alg === 'ES256' && await supabaseKeyOf(kid, env);
    if (!jwk || claims.role !== 'authenticated' || !claims.sub ||
        !(claims.exp > Date.now() / 1000)) {
      throw 0;
    }
    const key = await crypto.subtle.importKey('jwk',
      { kty: jwk.kty, crv: jwk.crv, x: jwk.x, y: jwk.y },
      { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
    const ok = await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, key,
      fromB64(signature), new TextEncoder().encode(`${head}.${body}`));
    if (!ok) throw 0;
    // People from before the move keep the id they had.
    return claims.app_metadata?.uid ?? claims.sub;
  } catch {
    throw new Refused(401, 'Sign in again.');
  }
}

/** Checks the sign-in of Firebase. Returns the user id. */
async function whoIs(token, env) {
  if (isFromSupabase(token, env)) return whoIsSupabase(token, env);
  try {
    const [head, body, signature] = token.split('.');
    const read = (part) => JSON.parse(new TextDecoder().decode(fromB64(part)));
    const { alg, kid } = read(head);
    const claims = read(body);
    const now = Date.now() / 1000;
    const jwk = alg === 'RS256' && await keyOf(kid, env);
    if (!jwk || claims.aud !== env.PROJECT || claims.exp < now || !claims.sub ||
        claims.iss !== `https://securetoken.google.com/${env.PROJECT}`) {
      throw 0;
    }
    const kind = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };
    const key = await crypto.subtle.importKey('jwk',
      { kty: jwk.kty, n: jwk.n, e: jwk.e }, kind, false, ['verify']);
    const ok = await crypto.subtle.verify(kind, key, fromB64(signature),
      new TextEncoder().encode(`${head}.${body}`));
    if (!ok) throw 0;
    return claims.sub;
  } catch {
    throw new Refused(401, 'Sign in again.');
  }
}

/** Turns the answer of Firestore into a normal object. */
function plain(value) {
  if ('mapValue' in value) return fields(value.mapValue);
  if ('arrayValue' in value) return (value.arrayValue.values ?? []).map(plain);
  if ('integerValue' in value) return Number(value.integerValue);
  if ('timestampValue' in value) return Date.parse(value.timestampValue);
  if ('nullValue' in value) return null;
  return Object.values(value)[0];
}
const fields = (map) =>
  Object.fromEntries(Object.entries(map.fields ?? {}).map(([k, v]) => [k, plain(v)]));

/** Reads as the sender, so the rules of Firebase decide what they may see. */
async function read(path, token, env, only = []) {
  if (isFromSupabase(token, env)) {
    const answer = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/db_peek`, {
      method: 'POST',
      headers: {
        apikey: env.SUPABASE_KEY,
        authorization: `Bearer ${token}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({ path, fields: [...new Set(only.map((f) => f.split('.')[0]))] }),
    });
    if (!answer.ok) throw new Refused(403, 'Refused.');
    return simple(await answer.json());
  }
  const url = new URL(`${env.FIRESTORE ?? 'https://firestore.googleapis.com'}/v1/projects/` +
    `${env.PROJECT}/databases/(default)/documents/${path}`);
  for (const field of only) url.searchParams.append('mask.fieldPaths', field);
  const answer = await fetch(url, { headers: { authorization: `Bearer ${token}` } });
  if (!answer.ok) throw new Refused(403, 'Firebase refused.');
  return fields(await answer.json());
}

/** The same for Supabase, where only times are special. */
function simple(value) {
  if (Array.isArray(value)) return value.map(simple);
  if (value === null || typeof value !== 'object') return value;
  if ('$t' in value) return value.$t / 1000;
  return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, simple(v)]));
}

const isId = (value) => typeof value === 'string' && /^[\w-]{1,200}$/.test(value);

const PLAYS = {
  whot: '🃏 Whot',
  ludo: '🎲 Ludo',
  trivia: '🇳🇬 Naija trivia',
  song: '🎧 Guess the song',
  charades: '🎭 Pidgin charades',
  debate: '🍛 Jollof debate',
};

function describe(m) {
  if (m.expiresAt) return 'Disappearing message';
  if (m.game) {
    if (m.game.step === 'ask') return 'Truth or dare?';
    return `${m.game.step === 'dare' ? 'Dare' : 'Truth'}: ${m.text}`;
  }
  if (m.play) return PLAYS[m.play.kind] ?? '🎮 A game';
  if (m.event) return `📅 ${m.event.title}`;
  if (m.poll) return `Poll: ${m.poll.question}`;
  if (m.text) return m.text;
  if (m.once) return 'View once photo';
  if (m.sticker) return 'Sticker';
  if (m.gif) return 'GIF';
  if (m.voice) return 'Voice message';
  return 'Photo';
}

async function notify(body, me, token, env) {
  let people, message, ttl;
  if (isId(body.call)) {
    const call = await read(`calls/${body.call}`, token, env,
      ['callerId', 'callerName', 'calleeId', 'conversationId', 'video', 'status', 'createdAt']);
    if (call.callerId !== me || call.status !== 'ringing' ||
        Date.now() - call.createdAt > 60e3) {
      throw new Refused(403, 'That call is over.');
    }
    people = [call.calleeId];
    ttl = 40; // Too late to answer after this.
    message = {
      type: 'call', id: body.call, chat: call.conversationId, from: me,
      name: call.callerName, text: `Incoming ${call.video ? 'video' : 'voice'} call`,
    };
  } else if (isId(body.chat) && isId(body.message)) {
    const [chat, sent] = await Promise.all([
      read(`conversations/${body.chat}`, token, env, ['members', 'names', 'isGroup', 'title', 'muted', 'archived']),
      // Not the picture, which can be large.
      read(`conversations/${body.chat}/messages/${body.message}`, token, env,
        ['senderId', 'text', 'sentAt', 'once', 'sticker', 'gif.url', 'voice.ms', 'game',
          'notice', 'unsent', 'expiresAt', 'poll.question', 'event.title', 'play.kind']),
    ]);
    if (sent.senderId !== me || sent.unsent || Date.now() - sent.sentAt > 10 * 60e3) {
      throw new Refused(403, 'Nothing to announce.');
    }
    // Of the small grey lines, only a new group call is worth a sound.
    if (sent.notice && !sent.text.startsWith('started a group')) return 0;
    people = chat.members.filter((id) =>
      id !== me && !chat.muted?.[id] && !chat.archived?.[id]);
    ttl = 7 * 24 * 3600;
    message = {
      type: 'message', id: body.message, chat: body.chat, from: me,
      name: chat.names?.[me] ?? 'Someone',
      group: chat.isGroup ? chat.title || 'Group' : '',
      text: [...describe(sent)].slice(0, 180).join(''),
    };
  } else {
    throw new Refused(400, 'What should be announced?');
  }
  const box = (id) => env.BOX.get(env.BOX.idFromName(id));
  if (!await box(me).isNew(message.id)) return 0;
  const vapid = await box(' key').vapid();
  const counts = await Promise.all(people.map((id) => box(id).push(message, { ttl }, vapid)));
  return counts.reduce((a, b) => a + b, 0);
}

async function answer(request, env) {
  const { pathname } = new URL(request.url);
  const box = (id) => env.BOX.get(env.BOX.idFromName(id));
  if (request.method === 'GET' && pathname === '/key') {
    return { key: (await box(' key').vapid()).publicKey };
  }
  if (request.method !== 'POST') throw new Refused(404, 'Nothing here.');
  const token = (request.headers.get('authorization') ?? '').replace('Bearer ', '');
  const me = await whoIs(token, env);
  const body = await request.json().catch(() => ({}));
  switch (pathname) {
    case '/subscribe': {
      const { endpoint, keys } = body;
      const url = URL.canParse(endpoint) ? new URL(endpoint) : null;
      const isKnown = url && (env.TEST_PUSH
        ? endpoint.startsWith(env.TEST_PUSH)
        : url.protocol === 'https:' && services.test(url.hostname));
      if (!isKnown || endpoint.length > 1000 || typeof keys?.p256dh !== 'string' ||
          typeof keys?.auth !== 'string' || keys.p256dh.length > 100 || keys.auth.length > 40) {
        throw new Refused(400, 'This browser is not supported.');
      }
      await box(me).add({ endpoint, keys: { p256dh: keys.p256dh, auth: keys.auth } });
      return { ok: true };
    }
    case '/unsubscribe':
      await box(me).remove([body.endpoint]);
      return { ok: true };
    case '/relay': {
      if (!env.RELAY_ID || !env.RELAY_KEY) throw new Refused(503, 'No relay is set up.');
      const login = await box(me).relay(me);
      if (!login) throw new Refused(502, 'The relay refused.');
      return login;
    }
    case '/notify':
      return { devices: await notify(body, me, token, env) };
  }
  throw new Refused(404, 'Nothing here.');
}

const cors = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, content-type',
  'access-control-max-age': '86400',
};

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return new Response(null, { headers: cors });
    try {
      return Response.json(await answer(request, env), { headers: cors });
    } catch (error) {
      if (!(error instanceof Refused)) console.log(error.stack ?? String(error));
      return Response.json({ error: error.status ? error.message : 'Something went wrong.' },
        { status: error.status ?? 500, headers: cors });
    }
  },
};
