// The values a document can hold, how they are written as JSON, and in which
// order they sort. The app has the same rules in lib/oracle/values.dart.
//
//   {"$t": 1700000000000000}   a time, in microseconds
//   {"$b": "aGVsbG8="}         bytes
//   {"$m": {"$odd": 1}}        a map with a key that starts with $
//   {"$f": ["time"]}           only in writes: something the server fills in

export class Time {
  constructor(us) { this.us = us; }
}

export class Bytes {
  constructor(base64) { this.base64 = base64; }
  get size() { return Buffer.byteLength(this.base64, 'base64'); }
}

/** Filled in by the server: time, delete, increment, union or remove. */
export class Fill {
  constructor(kind, value) { this.kind = kind; this.value = value; }
}

export class Refused extends Error {
  constructor(code, message) {
    super(message ?? code);
    this.code = code;
  }
}

const bad = (why) => new Refused('invalid-argument', why);

// Without a prototype, so a key such as __proto__ is only a key.
export const newMap = () => Object.create(null);
export const isMap = (v) => v !== null && typeof v === 'object' && !Array.isArray(v) &&
  !(v instanceof Time) && !(v instanceof Bytes) && !(v instanceof Fill);

export function decode(json, { fills = false, depth = 0 } = {}) {
  if (depth > 20) throw bad('Too deep.');
  const inner = { fills, depth: depth + 1 };
  if (json === null || typeof json === 'string' || typeof json === 'boolean') return json;
  if (typeof json === 'number') return json;
  if (Array.isArray(json)) return json.map((v) => decode(v, inner));
  if (typeof json !== 'object') throw bad('Unknown value.');
  const keys = Object.keys(json);
  if (keys.length === 1 && keys[0][0] === '$') {
    const value = json[keys[0]];
    switch (keys[0]) {
      case '$t':
        if (!Number.isSafeInteger(value)) throw bad('Bad time.');
        return new Time(value);
      case '$b':
        if (typeof value !== 'string') throw bad('Bad bytes.');
        return new Bytes(/^[A-Za-z0-9+/]*={0,2}$/.test(value) && value.length % 4 === 0
          ? value : Buffer.from(value, 'base64').toString('base64'));
      case '$m':
        if (!value || typeof value !== 'object' || Array.isArray(value)) throw bad('Bad map.');
        return mapFrom(value, inner);
      case '$f': {
        const [kind, what] = Array.isArray(value) ? value : [];
        if (!fills || !['time', 'delete', 'add', 'union', 'remove'].includes(kind)) break;
        if (kind === 'add' && typeof what !== 'number') break;
        if ((kind === 'union' || kind === 'remove') && !Array.isArray(what)) break;
        return new Fill(kind, what === undefined ? undefined : decode(what, { depth: depth + 1 }));
      }
    }
    throw bad('Unknown value.');
  }
  return mapFrom(json, inner);
}

function mapFrom(json, inner) {
  const map = newMap();
  for (const key of Object.keys(json)) map[key] = decode(json[key], inner);
  return map;
}

export function encode(value) {
  if (value === null || typeof value !== 'object') return value;
  if (value instanceof Time) return { $t: value.us };
  if (value instanceof Bytes) return { $b: value.base64 };
  if (Array.isArray(value)) return value.map(encode);
  const map = newMap();
  let isOdd = false;
  for (const key of Object.keys(value)) {
    isOdd ||= key[0] === '$';
    map[key] = encode(value[key]);
  }
  return isOdd ? { $m: map } : map;
}

export function same(a, b) {
  if (a === b) return true;
  if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return false;
  if (a instanceof Time) return b instanceof Time && a.us === b.us;
  if (a instanceof Bytes) return b instanceof Bytes && a.base64 === b.base64;
  if (Array.isArray(a)) {
    return Array.isArray(b) && a.length === b.length && a.every((v, i) => same(v, b[i]));
  }
  if (!isMap(a) || !isMap(b)) return false;
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length &&
    keys.every((k) => Object.hasOwn(b, k) && same(a[k], b[k]));
}

/** The longest text that can be searched for or sorted by. */
export const KEY_BYTES = 600;

/** Bytes that sort in the order of the values. Null if it can't be sorted. */
export function sortKey(value) {
  const tagged = (tag, rest = Buffer.alloc(0)) => Buffer.concat([Buffer.from([tag]), rest]);
  const number = (n) => {
    const b = Buffer.alloc(8);
    b.writeDoubleBE(n === 0 ? 0 : n);
    if (b[0] & 0x80) for (let i = 0; i < 8; i++) b[i] ^= 0xff;
    else b[0] ^= 0x80;
    return b;
  };
  if (value === null) return tagged(1);
  if (typeof value === 'boolean') return tagged(2, Buffer.from([value ? 1 : 0]));
  if (typeof value === 'number') return tagged(3, number(value));
  if (value instanceof Time) return tagged(4, number(value.us));
  if (typeof value === 'string') return tagged(5, Buffer.from(value).subarray(0, KEY_BYTES));
  return null;
}
