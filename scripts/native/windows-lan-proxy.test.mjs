import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer, request } from 'node:http';
import test from 'node:test';
import { createLanScope, startLanProxy } from './windows-lan-proxy.mjs';

test('IPv4 peer scope admits usable addresses in the selected subnet', () => {
  const scope = createLanScope('192.168.12.17', 28);
  for (const address of ['192.168.12.17', '192.168.12.30']) assert.equal(scope.allowsPeer(address), true);
  for (const address of ['192.168.12.16', '192.168.12.31', '192.168.12.32', '192.168.13.17', '127.0.0.1', '::ffff:192.168.12.17']) {
    assert.equal(scope.allowsPeer(address), false, address);
  }
  for (const scope of [['0.0.0.0', 24], ['::', 24], ['192.168.12.31', 28], ['192.168.12.17', 0], ['192.168.12.17', 31]]) {
    assert.throws(() => createLanScope(...scope));
  }
});

test('selected IPv4 listener relays HTTP only to the existing loopback application', async (t) => {
  let requests = 0;
  let config = { isConfigured: false };
  const application = createServer(async (incoming, outgoing) => {
    if (incoming.url === '/api/config') {
      outgoing.end(JSON.stringify(config));
      return;
    }
    requests++;
    const chunks = [];
    for await (const chunk of incoming) chunks.push(chunk);
    outgoing.setHeader('Set-Cookie', ['first=1', 'second=2']);
    outgoing.end(JSON.stringify({
      url: incoming.url, body: Buffer.concat(chunks).toString(), headers: incoming.headers,
      localAddress: incoming.socket.localAddress, peer: incoming.socket.remoteAddress,
    }));
  }).listen(0, '127.0.0.1');
  t.after(() => application.close());
  await once(application, 'listening');
  const proxy = startLanProxy({ address: '127.0.0.1', prefixLength: 24, listenPort: 0, appPort: application.address().port });
  t.after(() => proxy.close());
  await once(proxy, 'listening');
  assert.equal(proxy.address().address, '127.0.0.1');

  function send(path, headers) {
    return new Promise((resolve, reject) => {
      const req = request({ hostname: '127.0.0.1', port: proxy.address().port, method: 'POST', path, headers }, (response) => {
        const chunks = [];
        response.on('data', chunk => chunks.push(chunk));
        response.on('end', () => resolve({ status: response.statusCode, headers: response.headers, body: Buffer.concat(chunks).toString() }));
        response.on('error', reject);
      });
      req.on('error', reject);
      req.end('fixture-content');
    });
  }
  assert.equal((await send('/fixture')).status, 403);
  config = { isConfigured: 'true' };
  assert.equal((await send('/fixture')).status, 403);
  assert.equal(requests, 0);
  config = { isConfigured: true };

  const result = await send('/fixture?mode=upload', {
    Connection: 'close, x-discard', 'X-Discard': 'connection-specific',
    Forwarded: 'for=synthetic', 'X-Forwarded-For': 'synthetic', 'X-Real-IP': 'synthetic',
  });
  assert.equal(result.status, 200);
  assert.deepEqual(result.headers['set-cookie'], ['first=1', 'second=2']);
  const relayed = JSON.parse(result.body);
  assert.equal(relayed.url, '/fixture?mode=upload');
  assert.equal(relayed.body, 'fixture-content');
  assert.equal(relayed.localAddress, '127.0.0.1');
  assert.equal(relayed.peer, '127.0.0.1');
  assert.equal(relayed.headers['x-forwarded-for'], '127.0.0.1');
  assert.equal(relayed.headers['x-forwarded-host'], `127.0.0.1:${proxy.address().port}`);
  assert.equal(relayed.headers['x-lhv-native-lan'], '1');
  for (const name of ['forwarded', 'x-real-ip', 'x-discard']) assert.equal(relayed.headers[name], undefined);

  assert.equal((await send('/fixture', { Host: 'unrelated.invalid' })).status, 403);
  assert.equal((await send('//other.invalid/fixture')).status, 403);
  assert.equal((await send('/setup')).status, 403);
  assert.equal((await send('/api/setup')).status, 403);
  config = { isConfigured: false };
  assert.equal((await send('/fixture')).status, 403);
  assert.equal(requests, 1);
});
