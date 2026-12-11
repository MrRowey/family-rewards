import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createConnection } from 'node:net';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

async function launch(t) {
  const script = fileURLToPath(new URL('./windows-lan-entry.mjs', import.meta.url));
  const relay = spawn(process.execPath, [script], { stdio: ['pipe', 'pipe', 'inherit'], windowsHide: true });
  t.after(() => { if (relay.exitCode === null) relay.kill(); });
  const exited = once(relay, 'exit');
  const lines = createInterface({ input: relay.stdout });
  const ready = once(lines, 'line');
  relay.stdin.write(`${JSON.stringify({ address: '127.0.0.1', prefixLength: 24, listenPort: 0, appPort: 1 })}\n`);
  const [line] = await Promise.race([ready, exited.then(() => { throw new Error('LAN relay exited before binding'); })]);
  assert.match(line, /^LAN relay listening on \d+$/);
  const port = Number(line.split(' ').at(-1));
  const client = createConnection({ host: '127.0.0.1', port });
  t.after(() => client.destroy());
  await once(client, 'connect');
  return { relay, port, exited };
}

async function assertClosed(relay) {
  const [code, signal] = await relay.exited;
  assert.equal(signal, null);
  assert.equal(code, 0);
  const client = createConnection({ host: '127.0.0.1', port: relay.port });
  assert.equal((await once(client, 'error'))[0].code, 'ECONNREFUSED');
}

test('closing the launcher pipe closes the leased LAN socket', { timeout: 5000 }, async (t) => {
  const fixture = await launch(t);
  fixture.relay.stdin.write('continue\n');
  fixture.relay.stdin.end();
  await assertClosed(fixture);
});

test('the LAN socket closes when the launcher stops renewing the lease', { timeout: 20_000 }, async (t) => {
  const fixture = await launch(t);
  // Keep the pipe open to simulate a launcher waiting on Windows networking.
  await assertClosed(fixture);
});
