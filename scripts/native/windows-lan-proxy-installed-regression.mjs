import assert from 'node:assert/strict';
import { once } from 'node:events';
import { pathToFileURL } from 'node:url';

const [, , modulePath, appPort, phase] = process.argv;
if (process.env.GITHUB_ACTIONS !== 'true' || !/^\d+$/.test(process.env.GITHUB_RUN_ID) || appPort !== '33317' ||
    !['fresh', 'configured'].includes(phase)) {
  throw new Error('The full installer CI fixture is required');
}

const { startLanProxy } = await import(pathToFileURL(modulePath));
const proxy = startLanProxy({ address: '127.0.0.1', prefixLength: 24, listenPort: 0, appPort: Number(appPort) });
try {
  await once(proxy, 'listening');
  assert.equal(proxy.address().address, '127.0.0.1');
  const base = `http://127.0.0.1:${proxy.address().port}`;
  for (const [path, method] of [['/setup', 'GET'], ['/api/setup', 'POST']]) {
    assert.equal((await fetch(base + path, { method, signal: AbortSignal.timeout(5000) })).status, 403);
  }
  const response = await fetch(`${base}/api/health`, { signal: AbortSignal.timeout(5000) });
  if (phase === 'fresh') {
    assert.equal(response.status, 403);
    console.log('PASS: fresh installed application denies relay setup and application access before host onboarding');
  } else {
    assert.equal(response.status, 200);
    assert.equal((await response.json()).status, 'ok');
    console.log('PASS: packaged scoped relay forwards installed application health after host onboarding and keeps setup blocked');
  }
} finally {
  proxy.close();
  proxy.closeAllConnections();
}
