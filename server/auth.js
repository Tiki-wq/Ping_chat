// People sign in with Firebase, as before. This checks that a sign-in is real.
import { createPublicKey, verify } from 'node:crypto';
import { Refused } from './values.js';

const KEYS = 'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';

export class Auth {
  constructor(project, load = async () => (await fetch(KEYS, { signal: AbortSignal.timeout(10000) })).json()) {
    Object.assign(this, { project, load, byId: {}, loadedAt: 0 });
  }

  async keyOf(kid) {
    const age = Date.now() - this.loadedAt;
    // Not again and again for a made up key.
    if (age > 3600e3 || (!Object.hasOwn(this.byId, kid) && age > 60e3)) {
      const { keys } = await this.load();
      this.byId = Object.fromEntries(keys.map((jwk) => [jwk.kid, createPublicKey({ key: jwk, format: 'jwk' })]));
      this.loadedAt = Date.now();
    }
    return Object.hasOwn(this.byId, kid) ? this.byId[kid] : null;
  }

  /** {uid, claims}, or an error. */
  async check(token) {
    const wrong = new Refused('unauthenticated', 'Sign in again.');
    if (typeof token !== 'string' || token.length > 10000) throw wrong;
    const parts = token.split('.');
    if (parts.length !== 3) throw wrong;
    let head;
    let claims;
    try {
      [head, claims] = parts.slice(0, 2).map((p) => JSON.parse(Buffer.from(p, 'base64url')));
    } catch {
      throw wrong;
    }
    if (head?.alg !== 'RS256' || typeof head.kid !== 'string') throw wrong;
    const key = await this.keyOf(head.kid);
    const isReal = key && verify('RSA-SHA256', Buffer.from(`${parts[0]}.${parts[1]}`), key,
      Buffer.from(parts[2], 'base64url'));
    const now = Date.now() / 1000;
    if (!isReal || claims.aud !== this.project || typeof claims.sub !== 'string' || !claims.sub ||
        claims.iss !== `https://securetoken.google.com/${this.project}` ||
        !(claims.exp > now) || !(claims.iat < now + 300)) throw wrong;
    return { uid: claims.sub, claims };
  }
}
