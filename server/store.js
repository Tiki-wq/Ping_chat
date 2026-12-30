// Where the documents are kept. The real thing is an Oracle database. For
// tests and for trying things out on your own computer there is SQLite, which
// needs nothing installed. Both use the same tables and the same queries.
import { decode, encode } from './values.js';
import { indexRows, parentOf } from './query.js';

const TABLES = (raw, text, number, blob) => [
  `create table ping_docs (
    path ${text(500)} not null primary key,
    parent ${text(500)} not null,
    version ${number} not null,
    data ${blob} not null)`,
  'create index ping_docs_parent on ping_docs (parent, path)',
  // One row for each value that can be searched for.
  `create table ping_idx (
    parent ${text(500)} not null,
    field ${text(60)} not null,
    val ${raw(601)} not null,
    path ${text(500)} not null,
    constraint ping_idx_key primary key (parent, field, val, path))`,
  'create index ping_idx_path on ping_idx (path)',
  // Writes that were saved, so that one sent twice only counts once.
  `create table ping_done (
    id ${text(200)} not null primary key,
    saved_at ${number} not null)`,
];

const pack = (data) => Buffer.from(JSON.stringify(encode(data)));
const unpack = (row) => {
  const bytes = Buffer.from(row.DATA ?? row.data);
  return {
    path: row.PATH ?? row.path,
    version: Number(row.VERSION ?? row.version),
    size: bytes.length,
    data: decode(JSON.parse(bytes.toString())),
  };
};

class Store {
  /** The documents that exist, by path. */
  async load(paths) {
    const found = new Map();
    for (let i = 0; i < paths.length; i += 100) {
      const some = paths.slice(i, i + 100);
      const binds = Object.fromEntries(some.map((p, n) => [`p${n}`, p]));
      const rows = await this.read(`select path, version, data from ping_docs
        where path in (${some.map((_, n) => `:p${n}`).join(', ')})`, binds);
      for (const row of rows.map(unpack)) found.set(row.path, row);
    }
    return found;
  }

  sqlFor(query) {
    const binds = { parent: query.in };
    const from = [];
    const where = [];
    let n = 0;
    const bind = (value) => {
      binds[`b${n}`] = value;
      return `:b${n++}`;
    };
    const next = query.down ? '<' : '>';
    let main;
    let sort;
    const table = (alias, field) => {
      where.push(`${alias}.parent = :parent`, `${alias}.field = ${bind(field)}`);
      if (main) from.push(`join ping_idx ${alias} on ${alias}.path = ${main}.path`);
      else {
        main = alias;
        from.push(`ping_idx ${alias}`);
      }
    };
    if (query.by !== '') {
      table('s', query.by);
      sort = ['s.val', 's.path'];
      if (query.from) {
        const { key, path, after } = query.from;
        const k = bind(key);
        if (path === null) where.push(`s.val ${next}${after ? '' : '='} ${k}`);
        else {
          where.push(`(s.val ${next} ${k} or (s.val = ${bind(key)} and s.path ${next}${after ? '' : '='} ${bind(path)}))`);
        }
      }
    }
    for (const { field, column, op, key } of query.where) {
      let alias = 's';
      if (op === '==' || op === 'array-contains' || field !== query.by) {
        alias = `w${n}`;
        table(alias, column);
      }
      where.push(`${alias}.val ${op === '==' || op === 'array-contains' ? '=' : op} ${bind(key)}`);
      // Only values of the same kind. The first byte says which kind it is.
      if (op[0] === '<') where.push(`${alias}.val >= ${bind(Buffer.from([key[0]]))}`);
      if (op[0] === '>') where.push(`${alias}.val < ${bind(Buffer.from([key[0] + 1]))}`);
    }
    if (query.by === '') {
      const id = `${main ?? 'd'}.path`;
      if (!main) where.push('d.parent = :parent');
      sort = [id];
      if (query.from) where.push(`${id} ${next}${query.from.after ? '' : '='} ${bind(query.from.path)}`);
    }
    return { binds, from, where, main, order: sort.map((c) => c + (query.down ? ' desc' : '')).join(', ') };
  }

  async find(query) {
    const { binds, from, where, main, order } = this.sqlFor(query);
    const tables = main ? `${from.join(' ')} join ping_docs d on d.path = ${main}.path` : 'ping_docs d';
    const rows = await this.read(`select d.path, d.version, d.data from ${tables}
      where ${where.join(' and ')} order by ${order}
      ${query.limit ? this.first(query.limit) : ''}`, binds);
    return rows.map(unpack);
  }

  async count(query) {
    const { binds, from, where, main } = this.sqlFor(query);
    const [row] = await this.read(`select count(*) as n from ${main ? from.join(' ') : 'ping_docs d'}
      where ${where.join(' and ')}`, binds);
    const n = Number(row.N ?? row.n);
    return query.limit ? Math.min(n, query.limit) : n;
  }

  async wasDone(id) {
    return (await this.read('select id from ping_done where id = :id', { id })).length > 0;
  }

  /**
   * Saves changes of the form {path, before, after, version}, all or nothing.
   * [id] is noted in the same go.
   */
  async save(changes, id) {
    const remove = [];
    const add = [];
    for (const { path, before, after } of changes) {
      const parent = parentOf(path);
      const text = ([field, key]) => `${field} ${key.toString('hex')}`;
      const old = before ? indexRows(parent, before) : [];
      const now = after ? indexRows(parent, after) : [];
      const [had, has] = [new Set(old.map(text)), new Set(now.map(text))];
      const row = ([field, val]) => ({ parent, field, val, path });
      remove.push(...old.filter((r) => !has.has(text(r))).map(row));
      add.push(...now.filter((r) => !had.has(text(r))).map(row));
    }
    await this.together(async (run) => {
      for (const { path, before, after, version } of changes) {
        if (!after) {
          if (before) await run('delete from ping_docs where path = :path', { path });
        } else if (before) {
          await run('update ping_docs set version = :version, data = :data where path = :path',
            { version, data: pack(after), path });
        } else {
          await run('insert into ping_docs (path, parent, version, data) values (:path, :parent, :version, :data)',
            { path, parent: parentOf(path), version, data: pack(after) });
        }
      }
      for (const row of remove) {
        await run('delete from ping_idx where parent = :parent and field = :field and val = :val and path = :path', row);
      }
      for (const row of add) {
        await run('insert into ping_idx (parent, field, val, path) values (:parent, :field, :val, :path)', row);
      }
      if (id) {
        await run('insert into ping_done (id, saved_at) values (:id, :savedAt)', { id, savedAt: changes[0]?.version ?? Date.now() * 1000 });
      }
    });
  }

  forgetDone(before) {
    return this.together((run) => run('delete from ping_done where saved_at < :before', { before }));
  }

  async lastVersion() {
    const [row] = await this.read('select max(version) as n from ping_docs', {});
    return Number(row.N ?? row.n ?? 0);
  }

  /** Everything, a few hundred at a time, for a backup or a new index. */
  async* all() {
    let last = '';
    for (;;) {
      const rows = (await this.read(`select path, version, data from ping_docs
        ${last ? 'where path > :last' : ''} order by path ${this.first(200)}`, last ? { last } : {})).map(unpack);
      yield* rows;
      if (rows.length < 200) return;
      last = rows.at(-1).path;
    }
  }

  async reindex() {
    let count = 0;
    await this.together((run) => run('delete from ping_idx', {}));
    for await (const { path, data } of this.all()) {
      const parent = parentOf(path);
      const rows = indexRows(parent, data);
      if (!rows.length) continue;
      await this.together(async (run) => {
        for (const [field, val] of rows) {
          await run('insert into ping_idx (parent, field, val, path) values (:parent, :field, :val, :path)',
            { parent, field, val, path });
        }
      });
      count++;
    }
    return count;
  }
}

export class SqliteStore extends Store {
  static async open(file = ':memory:') {
    const { DatabaseSync } = await import('node:sqlite');
    const store = new SqliteStore();
    store.db = new DatabaseSync(file);
    store.db.exec('pragma journal_mode = wal');
    const isNew = !store.db.prepare("select 1 from sqlite_master where name = 'ping_docs'").get();
    if (isNew) TABLES(() => 'blob', () => 'text', 'integer', 'blob').forEach((sql) => store.db.exec(sql));
    return store;
  }

  first(n) { return `limit ${Number(n)}`; }

  async read(sql, binds) { return this.db.prepare(sql).all(binds); }

  async together(work) {
    this.db.exec('begin');
    try {
      // Nothing else can get in between: this never waits for anything.
      await work((sql, binds) => { this.db.prepare(sql).run(binds); });
      this.db.exec('commit');
    } catch (error) {
      this.db.exec('rollback');
      throw error;
    }
  }

  async close() { this.db.close(); }
}

export class OracleStore extends Store {
  static async open({ user, password, connectString }) {
    const { default: oracledb } = await import('oracledb');
    const store = new OracleStore();
    store.oracledb = oracledb;
    // The free database takes 20 connections in all. Some are left over for
    // backups and for looking at the data yourself.
    store.pool = await oracledb.createPool({
      user, password, connectString, poolMin: 2, poolMax: 12, poolIncrement: 1,
      queueTimeout: 20000, stmtCacheSize: 60,
    });
    const [{ N }] = await store.read("select count(*) as n from user_tables where table_name = 'PING_DOCS'", {});
    if (!N) {
      const sql = TABLES((n) => `raw(${n})`, (n) => `varchar2(${n} byte)`, 'number(19)', 'blob');
      for (const one of sql) await store.together((run) => run(one, {}));
    }
    return store;
  }

  first(n) { return `fetch first ${Number(n)} rows only`; }

  async using(work) {
    const connection = await this.pool.getConnection();
    let isBroken = true;
    try {
      connection.callTimeout = 20000;
      const result = await work(connection);
      isBroken = false;
      return result;
    } finally {
      await connection.close({ drop: isBroken }).catch(() => {});
    }
  }

  read(sql, binds) {
    const { oracledb } = this;
    return this.using(async (connection) => (await connection.execute(sql, binds, {
      outFormat: oracledb.OUT_FORMAT_OBJECT,
      fetchArraySize: 100,
      fetchTypeHandler: (column) =>
        (column.dbType === oracledb.DB_TYPE_BLOB ? { type: oracledb.BUFFER } : undefined),
    })).rows);
  }

  together(work) {
    return this.using(async (connection) => {
      try {
        await work((sql, binds) => connection.execute(sql, binds));
        await connection.commit();
      } catch (error) {
        await connection.rollback().catch(() => {});
        throw error;
      }
    });
  }

  close() { return this.pool.close(5); }
}

/** Chooses by the settings in .env. */
export function openStore(env = process.env) {
  if (env.SQLITE) return SqliteStore.open(env.SQLITE);
  for (const name of ['DB_USER', 'DB_PASSWORD', 'DB_CONNECT']) {
    if (!env[name]) throw new Error(`${name} is missing. See server/README.md.`);
  }
  return OracleStore.open({ user: env.DB_USER, password: env.DB_PASSWORD, connectString: env.DB_CONNECT });
}
