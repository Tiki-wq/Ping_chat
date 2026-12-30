// What a query asks for, and whether a document belongs in its answer.
import { Refused, isMap, newMap, sortKey, KEY_BYTES } from './values.js';

/**
 * Fields that can be searched or sorted by, for each collection. After adding
 * one, run "node tools.js reindex".
 */
export const INDEXES = {
  conversations: ['members[]'],
  messages: ['sentAt', 'senderId'],
  games: ['createdAt'],
  callers: ['callId'],
  signals: ['to'],
  users: ['username', 'searchName'],
  friendRequests: ['from', 'to'],
  follows: ['from', 'to'],
  stories: ['expiresAt'],
  saved: ['at'],
  calls: ['callerId', 'calleeId', 'status', 'createdAt'],
  communities: ['kind'],
  posts: ['at', 'by'],
  feedback: ['from', 'done', 'at'],
};

const OPS = ['==', '<', '<=', '>', '>=', 'array-contains'];
const wrong = (why) => new Refused('invalid-argument', why);

export const isPath = (path, segments) => typeof path === 'string' &&
  Buffer.byteLength(path) <= 500 && path.split('/').length % 2 === segments &&
  path.split('/').every((p) => p && p !== '.' && p !== '..' && !/[\0-\x1f]/.test(p));
export const isDoc = (path) => isPath(path, 0);
export const parentOf = (path) => path.slice(0, path.lastIndexOf('/'));
export const idOf = (path) => path.slice(path.lastIndexOf('/') + 1);
export const collectionOf = (parent) => parent.slice(parent.lastIndexOf('/') + 1);

/** Rows for the index of one document: [field, key]. */
export function indexRows(parent, data) {
  const rows = [];
  for (const field of INDEXES[collectionOf(parent)] ?? []) {
    const name = field.replace('[]', '');
    if (!Object.hasOwn(data, name)) continue;
    const values = field.endsWith('[]') ? data[name] : [data[name]];
    if (!Array.isArray(values)) continue;
    const keys = new Map(values.map((v) => sortKey(v)).filter(Boolean).map((k) => [k.toString('hex'), k]));
    for (const key of keys.values()) rows.push([field, key]);
  }
  return rows;
}

/**
 * From the app: {in: path, where: [[field, op, value]], by: [field, down],
 * from: {value?, id?, after}, limit}. The field "" is the id.
 */
export function readQuery(q, decode) {
  if (!q || !isPath(q.in, 1)) throw wrong('Bad collection.');
  const known = (field) => (INDEXES[collectionOf(q.in)] ?? []).includes(field);
  const key = (value) => {
    const k = sortKey(value);
    if (!k || k.length > KEY_BYTES) throw wrong('This can not be searched for.');
    return k;
  };
  const query = { in: q.in, where: [], by: '', down: false, from: null, limit: null };
  for (const [field, op, json] of q.where ?? []) {
    if (typeof field !== 'string' || !OPS.includes(op)) throw wrong('Bad filter.');
    const column = op === 'array-contains' ? `${field}[]` : field;
    if (!known(column)) {
      throw new Refused('failed-precondition', `${collectionOf(q.in)}.${column} is not in INDEXES.`);
    }
    const value = decode(json);
    query.where.push({ field, column, op, value, key: key(value) });
  }
  const range = query.where.find((w) => w.op !== '==' && w.op !== 'array-contains');
  if (q.by) {
    const [field, down] = q.by;
    if (field !== '' && !known(field)) {
      throw new Refused('failed-precondition', `${collectionOf(q.in)}.${field} is not in INDEXES.`);
    }
    if (range && range.field !== field) throw wrong('Sort by the field with the range.');
    Object.assign(query, { by: field, down: !!down });
  } else if (range) query.by = range.field;
  if (q.from) {
    const { value, id, after } = q.from;
    if (id !== undefined && typeof id !== 'string') throw wrong('Bad start.');
    query.from = {
      key: value === undefined ? null : key(decode(value)),
      path: id === undefined ? null : `${q.in}/${id}`,
      after: !!after,
    };
    if ((query.by !== '') !== (query.from.key !== null)) throw wrong('Bad start.');
    if (query.by === '' && query.from.path === null) throw wrong('Bad start.');
  }
  if (q.limit != null) {
    if (!Number.isInteger(q.limit) || q.limit < 1 || q.limit > 10000) throw wrong('Bad limit.');
    query.limit = q.limit;
  }
  return query;
}

const compare = {
  '==': (c) => c === 0, '<': (c) => c < 0, '<=': (c) => c <= 0, '>': (c) => c > 0, '>=': (c) => c >= 0,
};

export const comparePaths = (a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b));

/** Where a document stands in the answer: compare two of these with [order]. */
export function placeOf(query, path, data) {
  return { path, key: query.by === '' ? null : sortKey(data[query.by]) };
}

export function order(query, a, b) {
  const c = (a.key ? Buffer.compare(a.key, b.key) : 0) || comparePaths(a.path, b.path);
  return query.down ? -c : c;
}

export function belongs(query, path, data) {
  for (const { field, op, key } of query.where) {
    if (!Object.hasOwn(data, field)) return false;
    if (op === 'array-contains') {
      if (!Array.isArray(data[field]) || !data[field].some((v) => sortKey(v)?.equals(key))) return false;
      continue;
    }
    const mine = sortKey(data[field]);
    // Only values of the same kind are compared.
    if (!mine || mine[0] !== key[0] || !compare[op](Buffer.compare(mine, key))) return false;
  }
  if (query.by !== '' && (!Object.hasOwn(data, query.by) || !sortKey(data[query.by]))) return false;
  if (query.from) {
    const mine = placeOf(query, path, data);
    const { key, path: start, after } = query.from;
    let c = key ? Buffer.compare(mine.key, key) : 0;
    if (c === 0 && start !== null) c = comparePaths(path, start);
    if (query.down) c = -c;
    if (after ? c <= 0 : c < 0) return false;
  }
  return true;
}

/**
 * The least a query promises about every document in its answer. If the rules
 * can not say yes from this alone, the query is refused, even when it happens
 * to find only documents that are allowed. Firestore does the same.
 */
export function promiseOf(query) {
  const data = newMap();
  for (const { field, op, value } of query.where) {
    if (op === '==') data[field] = value;
    if (op === 'array-contains') data[field] = [value];
  }
  return data;
}

export const isData = isMap;
