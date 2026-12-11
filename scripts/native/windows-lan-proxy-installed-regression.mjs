import assert from 'node:assert/strict';
import { once } from 'node:events';
import { pathToFileURL } from 'node:url';

const [, , modulePath, appPort] = process.argv;
if (process.env.GITHUB_ACTIONS !== 'true' || !/^\d+$/.test(process.env.GITHUB_RUN_ID) || appPort !== '33317') {
  throw new Error('The full installer CI fixture is required');
}

const { startLanProxy } = await import(pathToFileURL(modulePath));
const proxy = startLanProxy({ address: '127.0.0.1', prefixLength: 24, listenPort: 0, appPort: Number(appPort) });
try {
  await once(proxy, 'listening');
  assert.equal(proxy.address().address, '127.0.0.1');
  const response = await fetch(`http://127.0.0.1:${proxy.address().port}/api/health`, { signal: AbortSignal.timeout(5000) });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).status, 'ok');
  console.log('PASS: packaged scoped relay forwarded HTTP health to the installed loopback application');
} finally {
  proxy.close();
  proxy.closeAllConnections();
}
