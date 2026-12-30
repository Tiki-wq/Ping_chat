// Reads firestore.rules, so Ping has one set of rules for both databases.
// It knows the part of the language that Ping uses, and refuses to start if
// the file has anything else in it. Whatever goes wrong while checking a rule
// means no.
import { Bytes, Refused, Time, isMap, newMap, same } from './values.js';

class Path { constructor(text) { this.text = text; } }
class Duration { constructor(us) { this.us = us; } }
class Keys { constructor(items) { this.items = items; } }
class Diff { constructor(a, b) { this.a = a; this.b = b; } }

/** A rule wants a document that has not been loaded yet. */
class Need extends Error {
  constructor(path) { super(path); this.path = path; }
}

const PREFIX = '/databases/(default)/documents/';

// --- Reading the file ------------------------------------------------------

function tokens(text) {
  const all = [];
  const kinds = /\s+|\/\/[^\n]*|\/\*[\s\S]*?\*\/|('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")|(\d+(?:\.\d+)?)|([A-Za-z_]\w*)|(\|\||&&|==|!=|<=|>=|\$\(|[-+*/%<>!?:;,.(){}[\]=])/y;
  let at = 0;
  while (at < text.length) {
    kinds.lastIndex = at;
    const m = kinds.exec(text);
    if (!m) throw new Error(`firestore.rules: unexpected "${text.slice(at, at + 20)}"`);
    const place = { at, end: kinds.lastIndex };
    if (m[1]) {
      const inside = m[1].slice(1, -1).replace(/\\(.)/g, (_, c) => ({ n: '\n', t: '\t' })[c] ?? c);
      all.push({ kind: 'text', value: inside, ...place });
    } else if (m[2]) all.push({ kind: 'number', value: Number(m[2]), ...place });
    else if (m[3]) all.push({ kind: 'name', value: m[3], ...place });
    else if (m[4]) all.push({ kind: 'sign', value: m[4], ...place });
    at = kinds.lastIndex;
  }
  all.push({ kind: 'end', value: '', at, end: at });
  return all;
}

function parse(text) {
  const all = tokens(text);
  let i = 0;
  const peek = (value) => all[i].kind !== 'text' && all[i].value === value;
  const fail = (wanted) => {
    const line = text.slice(0, all[i].at).split('\n').length;
    throw new Error(`firestore.rules, line ${line}: expected ${wanted}, found "${all[i].value}"`);
  };
  const take = (value) => (peek(value) ? all[i++] : fail(`"${value}"`));
  const maybe = (value) => (peek(value) ? (i++, true) : false);
  const name = () => (all[i].kind === 'name' ? all[i++].value : fail('a name'));

  // Weakest first.
  const levels = [['||'], ['&&'], ['==', '!='], ['<', '>', '<=', '>=', 'in', 'is'],
    ['+', '-'], ['*', '/', '%']];

  function expression() {
    const test = binary(0);
    if (!maybe('?')) return test;
    const yes = expression();
    take(':');
    return { op: 'if', test, yes, no: expression() };
  }

  function binary(level) {
    if (level === levels.length) return unary();
    let left = binary(level + 1);
    while (all[i].kind !== 'text' && levels[level].includes(all[i].value)) {
      const op = all[i++].value;
      left = op === 'is'
        ? { op: 'is', value: left, type: name() }
        : { op, left, right: binary(level + 1) };
    }
    return left;
  }

  function unary() {
    if (maybe('!')) return { op: 'not', value: unary() };
    if (maybe('-')) return { op: 'minus', value: unary() };
    let value = primary();
    for (;;) {
      if (maybe('.')) {
        const field = name();
        value = peek('(')
          ? { op: 'method', on: value, name: field, args: list('(', ')') }
          : { op: 'field', on: value, name: field };
      } else if (maybe('[')) {
        value = { op: 'item', on: value, key: expression() };
        take(']');
      } else return value;
    }
  }

  function list(open, close) {
    take(open);
    const items = [];
    while (!peek(close)) {
      items.push(expression());
      if (!maybe(',')) break;
    }
    take(close);
    return items;
  }

  function path() {
    const parts = [];
    while (maybe('/')) {
      if (maybe('$(')) {
        parts.push(expression());
        take(')');
      } else parts.push({ op: 'value', value: name() });
    }
    return { op: 'path', parts };
  }

  function primary() {
    const t = all[i];
    if (t.kind === 'text' || t.kind === 'number') return i++, { op: 'value', value: t.value };
    if (peek('/')) return path();
    if (peek('[')) return { op: 'list', items: list('[', ']') };
    if (peek('{')) { i++; take('}'); return { op: 'map' }; }
    if (maybe('(')) {
      const value = expression();
      take(')');
      return value;
    }
    const word = name();
    if (word === 'true' || word === 'false') return { op: 'value', value: word === 'true' };
    if (word === 'null') return { op: 'value', value: null };
    if (peek('(')) return { op: 'call', name: word, args: list('(', ')') };
    return { op: 'name', name: word };
  }

  function block(outer) {
    const here = { parts: [], allows: [], matches: [], functions: newMap(), outer };
    take('{');
    while (!maybe('}')) {
      if (maybe('function')) {
        const title = name();
        take('(');
        const params = [];
        while (!peek(')')) {
          params.push(name());
          if (!maybe(',')) break;
        }
        take(')');
        take('{');
        const lets = [];
        while (maybe('let')) {
          const variable = name();
          take('=');
          lets.push([variable, expression()]);
          take(';');
        }
        take('return');
        const body = expression();
        maybe(';');
        take('}');
        here.functions[title] = { params, lets, body, home: here };
      } else if (maybe('allow')) {
        const what = [];
        do what.push(name()); while (maybe(','));
        let test = { op: 'value', value: true };
        if (maybe(':')) {
          take('if');
          test = expression();
        }
        maybe(';');
        const kinds = what.flatMap((w) => ({
          read: ['get', 'list'], write: ['create', 'update', 'delete'],
        })[w] ?? [w]);
        for (const kind of kinds) {
          if (!['get', 'list', 'create', 'update', 'delete'].includes(kind)) fail('a kind of access');
        }
        here.allows.push({ kinds, test });
      } else if (maybe('match')) {
        const parts = [];
        while (maybe('/')) {
          if (maybe('{')) {
            parts.push({ name: name() });
            // {name=**} is not used by Ping, so it is not supported.
            take('}');
          } else parts.push({ is: name() });
        }
        const inner = block(here);
        inner.parts = parts;
        here.matches.push(inner);
      } else fail('a rule');
    }
    return here;
  }

  if (maybe('rules_version')) {
    take('=');
    i++;
    maybe(';');
  }
  take('service');
  name(); take('.'); name();
  const top = block(null);
  if (all[i].kind !== 'end') fail('the end');
  return top;
}

// --- Checking --------------------------------------------------------------

const no = (why) => new Error(why);
const typeOf = (v) => v === null ? 'null'
  : typeof v === 'string' ? 'string'
  : typeof v === 'boolean' ? 'bool'
  : typeof v === 'number' ? 'number'
  : Array.isArray(v) ? 'list'
  : v instanceof Time ? 'timestamp'
  : v instanceof Bytes ? 'bytes'
  : v instanceof Path ? 'path'
  : v instanceof Duration ? 'duration'
  : v instanceof Keys ? 'set'
  : v instanceof Diff ? 'diff' : 'map';

function fieldOf(on, key) {
  if (typeOf(on) !== 'map' || !Object.hasOwn(on, key)) throw no(`No field ${key}.`);
  return on[key];
}

const contains = (items, value) => items.some((v) => same(v, value));
const itemsOf = (v) => {
  if (Array.isArray(v)) return v;
  if (v instanceof Keys) return v.items;
  throw no('Not a list.');
};

const patterns = new Map();
function matches(text, pattern) {
  if (typeof text !== 'string' || typeof pattern !== 'string') throw no('Not a text.');
  if (!patterns.has(pattern)) patterns.set(pattern, new RegExp(`^(?:${pattern})$`, 'u'));
  return patterns.get(pattern).test(text);
}

const methods = {
  map: {
    keys: (m) => new Keys(Object.keys(m)),
    size: (m) => Object.keys(m).length,
    get: (m, key, other) => (Object.hasOwn(m, key) ? m[key] : other),
    diff: (m, other) => {
      if (typeOf(other) !== 'map') throw no('Not a map.');
      return new Diff(m, other);
    },
  },
  diff: {
    affectedKeys: ({ a, b }) => new Keys([...new Set([...Object.keys(a), ...Object.keys(b)])]
      .filter((k) => !(Object.hasOwn(a, k) && Object.hasOwn(b, k) && same(a[k], b[k])))),
  },
  list: {
    size: (l) => l.length,
    hasAll: (l, other) => itemsOf(other).every((v) => contains(l, v)),
    hasAny: (l, other) => itemsOf(other).some((v) => contains(l, v)),
    hasOnly: (l, other) => l.every((v) => contains(itemsOf(other), v)),
    concat: (l, other) => [...l, ...itemsOf(other)],
    removeAll: (l, other) => l.filter((v) => !contains(itemsOf(other), v)),
    join: (l, between) => {
      if (!l.every((v) => typeof v === 'string')) throw no('Not all text.');
      return l.join(between);
    },
  },
  string: {
    size: (s) => [...s].length,
    matches,
  },
  bytes: { size: (b) => b.size },
};
methods.set = {
  size: (s) => s.items.length,
  hasAll: (s, other) => methods.list.hasAll(s.items, other),
  hasAny: (s, other) => methods.list.hasAny(s.items, other),
  hasOnly: (s, other) => methods.list.hasOnly(s.items, other),
};

const UNITS = { w: 604800e6, d: 86400e6, h: 3600e6, m: 60e6, s: 1e6, ms: 1e3 };

/** The rules of one match block, with the names from its path. */
class Scope {
  constructor(block, names, ask, depth = 0) {
    Object.assign(this, { block, names, ask, depth });
  }

  functionNamed(name) {
    for (let b = this.block; b; b = b.outer) if (Object.hasOwn(b.functions, name)) return b.functions[name];
    throw no(`No function ${name}.`);
  }

  bool(node) {
    const value = this.value(node);
    if (typeof value !== 'boolean') throw no('Not true or false.');
    return value;
  }

  /** Like in Firestore, one clear side is enough even if the other fails. */
  either(node, clear) {
    let error;
    for (const side of [node.left, node.right]) {
      try {
        if (this.bool(side) === clear) return clear;
      } catch (e) {
        if (e instanceof Need) throw e;
        error ??= e;
      }
    }
    if (error) throw error;
    return !clear;
  }

  value(node) {
    switch (node.op) {
      case 'value': return node.value;
      case 'list': return node.items.map((n) => this.value(n));
      case 'map': return newMap();
      case 'name':
        if (Object.hasOwn(this.names, node.name)) return this.names[node.name];
        if (node.name === 'request') return this.ask.request;
        if (node.name === 'resource') return this.ask.resource;
        throw no(`Nothing called ${node.name}.`);
      case 'path': {
        const parts = node.parts.map((n) => {
          const part = this.value(n);
          if (typeof part !== 'string' || !part || part.includes('/')) throw no('Bad path.');
          return part;
        });
        return new Path(`/${parts.join('/')}`);
      }
      case 'if': return this.value(this.bool(node.test) ? node.yes : node.no);
      case 'not': return !this.bool(node.value);
      case 'minus': return -this.value(node.value);
      case '||': return this.either(node, true);
      case '&&': return this.either(node, false);
      case '==': return same(this.value(node.left), this.value(node.right));
      case '!=': return !same(this.value(node.left), this.value(node.right));
      case 'is': {
        const value = this.value(node.value);
        const type = typeOf(value);
        if (node.type === 'int') return Number.isInteger(value);
        if (node.type === 'float') return type === 'number';
        return type === node.type;
      }
      case 'in': {
        const item = this.value(node.left);
        const all = this.value(node.right);
        if (typeOf(all) === 'map') return Object.hasOwn(all, item);
        return contains(itemsOf(all), item);
      }
      case 'field': return fieldOf(this.value(node.on), node.name);
      case 'item': {
        const on = this.value(node.on);
        const key = this.value(node.key);
        if (Array.isArray(on)) {
          if (!Number.isInteger(key) || key < 0 || key >= on.length) throw no('No such item.');
          return on[key];
        }
        return fieldOf(on, key);
      }
      case 'method': return this.method(node);
      case 'call': return this.call(node);
    }
    return this.sum(node.op, this.value(node.left), this.value(node.right));
  }

  sum(op, a, b) {
    const [x, y] = [typeOf(a), typeOf(b)];
    if (op === '+' || op === '-') {
      if (x === 'string' && y === 'string' && op === '+') return a + b;
      const second = op === '+' ? 1 : -1;
      if (x === 'number' && y === 'number') return a + second * b;
      if (x === 'timestamp' && y === 'duration') return new Time(a.us + second * b.us);
      if (x === 'duration' && y === 'duration') return new Duration(a.us + second * b.us);
      if (x === 'timestamp' && y === 'timestamp' && op === '-') return new Duration(a.us - b.us);
      throw no('Cannot add these.');
    }
    if ('*/%'.includes(op)) {
      if (x !== 'number' || y !== 'number') throw no('Not numbers.');
      return op === '*' ? a * b : op === '/' ? a / b : a % b;
    }
    if (x !== y || !['number', 'string', 'timestamp', 'duration'].includes(x)) {
      throw no('Cannot compare these.');
    }
    const [m, n] = x === 'timestamp' || x === 'duration' ? [a.us, b.us] : [a, b];
    return op === '<' ? m < n : op === '>' ? m > n : op === '<=' ? m <= n : m >= n;
  }

  method(node) {
    if (node.on.op === 'name' && node.on.name === 'duration' && node.name === 'value') {
      const [count, unit] = node.args.map((n) => this.value(n));
      return new Duration(count * UNITS[unit]);
    }
    const on = this.value(node.on);
    const kind = methods[typeOf(on)];
    if (!kind || !Object.hasOwn(kind, node.name)) throw no(`No ${node.name} on this.`);
    return kind[node.name](on, ...node.args.map((n) => this.value(n)));
  }

  call(node) {
    const args = node.args.map((n) => this.value(n));
    if (['get', 'exists', 'getAfter', 'existsAfter'].includes(node.name)) {
      if (!(args[0] instanceof Path) || !args[0].text.startsWith(PREFIX)) throw no('Bad path.');
      const path = args[0].text.slice(PREFIX.length);
      const data = this.ask.load(path, node.name.endsWith('After'));
      if (node.name.startsWith('exists')) return data !== null;
      if (data === null) throw no(`${path} is not there.`);
      return resourceOf(path, data);
    }
    const f = this.functionNamed(node.name);
    if (this.depth > 20) throw no('Too deep.');
    const names = { ...namesAt(f.home, this) };
    f.params.forEach((p, n) => { names[p] = args[n]; });
    const inside = new Scope(f.home, names, this.ask, this.depth + 1);
    for (const [name, value] of f.lets) names[name] = inside.value(value);
    return inside.value(f.body);
  }
}

/** A function only sees the names of the block it was written in. */
function namesAt(home, scope) {
  const names = newMap();
  for (let b = home; b; b = b.outer) {
    for (const part of b.parts) if (part.name) names[part.name] = scope.ask.wildcards[part.name];
  }
  return names;
}

function resourceOf(path, data) {
  const r = newMap();
  r.data = data;
  r.id = path.split('/').at(-1);
  return r;
}

function find(block, parts, names, found) {
  for (const inner of block.matches) {
    if (inner.parts.length > parts.length) continue;
    const mine = { ...names };
    const fits = inner.parts.every((p, n) => {
      if (p.name) return (mine[p.name] = parts[n]), true;
      return p.is === parts[n];
    });
    if (!fits) continue;
    const rest = parts.slice(inner.parts.length);
    if (rest.length === 0) found.push([inner, mine]);
    else find(inner, rest, mine, found);
  }
  return found;
}

/** Every function and method that is called has to be known. */
function checkNames(block) {
  const known = new Set(Object.values(methods).flatMap((m) => Object.keys(m)).concat('value'));
  const seen = (b, name) => {
    for (; b; b = b.outer) if (Object.hasOwn(b.functions, name)) return true;
    return ['get', 'exists', 'getAfter', 'existsAfter'].includes(name);
  };
  const walk = (node, home) => {
    if (!node || typeof node !== 'object') return;
    if (Array.isArray(node)) return node.forEach((n) => walk(n, home));
    if (node.op === 'call' && !seen(home, node.name)) throw new Error(`firestore.rules: no function ${node.name}`);
    if (node.op === 'method' && !known.has(node.name)) throw new Error(`firestore.rules: .${node.name}() is not supported`);
    for (const [key, value] of Object.entries(node)) if (key !== 'home') walk(value, home);
  };
  for (const f of Object.values(block.functions)) walk([f.lets, f.body], block);
  for (const a of block.allows) walk(a.test, block);
  block.matches.forEach(checkNames);
}

export class Rules {
  constructor(text) {
    this.top = parse(text);
    checkNames(this.top);
  }

  /**
   * True if [user] may do [kind] with the document at [path].
   *
   * [load] gets a document, as it is now or as it will be after the write.
   * Everything a rule looked at is added to [seen], so that whoever follows a
   * document can be checked again when one of those changes.
   */
  async allows({ kind, path, user, time, resource = null, after = null, query, load, seen }) {
    const loaded = new Map();
    const names = newMap();
    const request = newMap();
    request.auth = user ? Object.assign(newMap(), { uid: user.uid, token: user.claims }) : null;
    request.time = new Time(time);
    request.method = kind;
    request.resource = after && resourceOf(path, after);
    request.query = Object.assign(newMap(), query);
    const parts = `${PREFIX}${path}`.slice(1).split('/');
    const found = find(this.top, parts, names, []);
    for (;;) {
      try {
        return found.some(([block, wildcards]) => {
          const ask = {
            request, wildcards,
            resource: resource && resourceOf(path, resource),
            load: (wanted, isAfter) => {
              const key = `${isAfter ? 'after' : 'now'} ${wanted}`;
              if (!loaded.has(key)) throw new Need([wanted, isAfter, key]);
              return loaded.get(key);
            },
          };
          return block.allows.some(({ kinds, test }) => {
            if (!kinds.includes(kind)) return false;
            try {
              return new Scope(block, wildcards, ask).bool(test);
            } catch (e) {
              if (e instanceof Need) throw e;
              return false;
            }
          });
        });
      } catch (e) {
        if (!(e instanceof Need)) throw e;
        const [wanted, isAfter, key] = e.path;
        if (loaded.size > 30) throw new Refused('permission-denied');
        seen?.add(wanted);
        loaded.set(key, await load(wanted, isAfter));
      }
    }
  }
}
