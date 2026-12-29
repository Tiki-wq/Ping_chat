// Encrypts and signs web notifications (RFC 8291 and RFC 8292).
const text = new TextEncoder();

export const toB64 = (bytes) =>
  btoa(String.fromCharCode(...new Uint8Array(bytes)))
    .replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');

export const fromB64 = (s) =>
  Uint8Array.from(atob(s.replaceAll('-', '+').replaceAll('_', '/')), (c) => c.charCodeAt(0));

function join(...parts) {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

async function hkdf(salt, secret, info, length) {
  const key = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits(
    { name: 'HKDF', hash: 'SHA-256', salt, info }, key, length * 8));
}

const curve = { name: 'ECDH', namedCurve: 'P-256' };

/** Only the browser that made this subscription can read the result. */
export async function encrypt(keys, message, test) {
  const theirs = fromB64(keys.p256dh);
  const mine = test?.pair ?? await crypto.subtle.generateKey(curve, true, ['deriveBits']);
  const minePublic = new Uint8Array(await crypto.subtle.exportKey('raw', mine.publicKey));
  const shared = new Uint8Array(await crypto.subtle.deriveBits(
    { name: 'ECDH', public: await crypto.subtle.importKey('raw', theirs, curve, false, []) },
    mine.privateKey, 256));
  const salt = test?.salt ?? crypto.getRandomValues(new Uint8Array(16));
  const secret = await hkdf(fromB64(keys.auth), shared,
    join(text.encode('WebPush: info\0'), theirs, minePublic), 32);
  const key = await crypto.subtle.importKey('raw',
    await hkdf(salt, secret, text.encode('Content-Encoding: aes128gcm\0'), 16),
    'AES-GCM', false, ['encrypt']);
  const nonce = await hkdf(salt, secret, text.encode('Content-Encoding: nonce\0'), 12);
  const body = new Uint8Array(await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv: nonce }, key, join(text.encode(message), Uint8Array.of(2))));
  return join(salt, Uint8Array.of(0, 0, 16, 0, minePublic.length), minePublic, body);
}

/** Proves to the push service who is sending. */
export async function sign(vapid, endpoint, contact) {
  const part = (o) => toB64(text.encode(JSON.stringify(o)));
  const claims = part({ typ: 'JWT', alg: 'ES256' }) + '.' + part({
    aud: new URL(endpoint).origin,
    exp: Math.floor(Date.now() / 1000) + 12 * 3600,
    sub: contact,
  });
  const key = await crypto.subtle.importKey('jwk', vapid.privateKey,
    { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' }, key, text.encode(claims));
  return `vapid t=${claims}.${toB64(signature)}, k=${vapid.publicKey}`;
}

export async function newVapid() {
  const pair = await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const { kty, crv, x, y, d } = await crypto.subtle.exportKey('jwk', pair.privateKey);
  return {
    publicKey: toB64(await crypto.subtle.exportKey('raw', pair.publicKey)),
    privateKey: { kty, crv, x, y, d },
  };
}
