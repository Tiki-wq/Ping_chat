// A server for test/oracle_test.dart, with an empty database in memory. It
// makes sign-ins for anybody who asks, so it only listens on this computer.
import { createServer } from 'node:http';
import { newStore, start, tokenFor } from './test/help.js';

let store = await newStore();
let server = await start(store);
const { port } = server;

const control = createServer(async (request, response) => {
  const url = new URL(request.url, 'http://localhost');
  if (url.pathname === '/token') response.end(tokenFor(url.searchParams.get('uid')));
  else if (url.pathname === '/drop') {
    server.connections.forEach((c) => c.socket.terminate());
    response.end();
  } else if (url.pathname === '/admin') {
    // As if somebody added it by hand.
    await server.ping.store.save([{ path: `admins/${url.searchParams.get('uid')}`, before: null, after: {}, version: 1 }]);
    server.ping.cache.clear();
    response.end();
  }
});
control.listen(0, '127.0.0.1', () => console.log(JSON.stringify({ port, control: control.address().port })));
// Never outlives the test.
process.stdin.on('end', () => process.exit(0)).resume();
