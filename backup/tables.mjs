// Everything that can't be made again. Counters and answers that Ping only
// keeps for a day are left out.
import fs from 'node:fs';
import pg from 'pg';

export const tables = {
  'auth.users': 'id',
  'auth.identities': 'id',
  'public.docs': 'kind, path',
  'ping.referrals': 'who',
};

/// Only talks to a server that proves it is Supabase.
export async function connect(options) {
  const here = ['localhost', '127.0.0.1'].includes(options.host);
  const db = new pg.Client({
    database: process.env.PING_DB ?? 'postgres', port: 5432, connectionTimeoutMillis: 20000, ...options,
    ssl: here ? false : { ca: fs.readFileSync(new URL('supabase-ca.pem', import.meta.url), 'utf8') },
  });
  // Losing the connection also ends the query that is running, which says so.
  db.on('error', () => {});
  await db.connect();
  return db;
}
